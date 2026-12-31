import AppKit
import FolderCompareTestSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Copied changes in a window of several files: they survive going to another file, the list
/// marks them, Save writes every file, and closing asks once for all of them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CollectionSavingTests {
  /// A window that compares two folders the user chose, with a project in them.
  @MainActor
  final class Fixture {
    let folders: SampleFolders
    let collection: FileCollection
    let prompts = PromptRecorder()
    let readings = ReadingHold()
    let comparisons = ComparisonHold()
    let controller: SessionWindowController
    private(set) var outcomes: [String] = []

    init(waitsForEveryFile: Bool = false) async throws {
      folders = try SampleFolders()
      try folders.fillWithProject()
      collection = await FileCollection.compared(folders)
      controller = try await Windows.controller(
        for: collection, prompts: prompts, readFile: readings.readFile,
        recompute: comparisons.recompute)
      if waitsForEveryFile {
        // Every file shows its headers above empty panes before its lines.
        controller.fileWait = 0
      }
      controller.onFinish = { [weak self] outcome in
        self?.outcomes.append(outcome == .saved ? "saved" : "cancelled")
      }
    }

    isolated deinit {
      // A window that asked stands among the windows of the app, toolbar and all, until it
      // closes.
      controller.close()
      readings.release()
      comparisons.release()
    }

    /// Shows the file at `path` of the collection and waits until it shows its lines.
    func show(_ path: String) async throws {
      let index = try #require(collection.files.firstIndex { $0.path == path })
      controller.showFile(at: index)
      await controller.fileLoad?.value
      #expect(controller.collectionNavigator?.shownFile?.path == path)
    }

    /// Copies every change of the file in view to the right and waits for it.
    func copyAllToRight() async {
      controller.copyAllChangesToRight(nil)
      await controller.comparisonSwitcher.copying?.value
    }

    /// Copies the first change of the file in view to the right, or to the left, and waits.
    func copyFirstChange(toRight: Bool) async {
      controller.presentation.jump(to: 0)
      if toRight {
        controller.copyToRight(nil)
      } else {
        controller.copyToLeft(nil)
      }
      await controller.comparisonSwitcher.copying?.value
    }

    func right(_ path: String) throws -> Data {
      try Data(contentsOf: folders.right.appending(path: path))
    }

    func left(_ path: String) throws -> Data {
      try Data(contentsOf: folders.left.appending(path: path))
    }

    var markedPaths: Set<String> {
      controller.collectionLayout?.fileList.changedPaths ?? []
    }

    var shownRight: Data? {
      controller.presentation.changes.session.inputs.b.bytes
    }
  }

  @Test(arguments: [false, true])
  func changesSurviveGoingToAnotherFileAndBack(waitsForEveryFile: Bool) async throws {
    let fixture = try await Fixture(waitsForEveryFile: waitsForEveryFile)
    let readme = try fixture.right("README.md")
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    let copied = try #require(fixture.shownRight)
    #expect(fixture.markedPaths == ["README.md"])

    try await fixture.show("VERSION")
    #expect(fixture.markedPaths == ["README.md"])
    #expect(fixture.controller.window?.isDocumentEdited == true)
    #expect(fixture.controller.canPerform(.save))
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == false)

    try await fixture.show("README.md")
    #expect(fixture.shownRight == copied)
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == true)
    #expect(fixture.controller.presentation.changes.blocks.isEmpty)
    #expect(try fixture.right("README.md") == readme)
    #expect(fixture.markedPaths == ["README.md"])
  }

  @Test func saveWritesEveryChangedFileAndTheDotsGo() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    await fixture.copyAllToRight()
    #expect(fixture.markedPaths == ["README.md", "VERSION"])

    #expect(await fixture.controller.saveChangedFiles())

    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(try fixture.right("VERSION") == fixture.left("VERSION"))
    #expect(fixture.markedPaths.isEmpty)
    #expect(fixture.controller.window?.isDocumentEdited == false)
    #expect(!fixture.controller.canPerform(.save))
    #expect(fixture.prompts.questions.isEmpty)

    try await fixture.show("README.md")
    #expect(fixture.controller.presentation.changes.blocks.isEmpty)
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == false)
  }

  @Test func closingAsksOnceForEveryChangedFile() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    await fixture.copyAllToRight()
    fixture.prompts.unsavedChangesChoice = .save

    #expect(await fixture.controller.closeAskingFirst())

    #expect(fixture.prompts.questions == ["save changes to VERSION, README.md"])
    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(try fixture.right("VERSION") == fixture.left("VERSION"))
    #expect(fixture.outcomes == ["saved"])
  }

  @Test func dontSaveLeavesEveryFileAsItWas() async throws {
    let fixture = try await Fixture()
    let readme = try fixture.right("README.md")
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    fixture.prompts.unsavedChangesChoice = .discard

    #expect(await fixture.controller.closeAskingFirst())

    #expect(fixture.prompts.questions == ["save changes to README.md"])
    #expect(try fixture.right("README.md") == readme)
    #expect(fixture.outcomes == ["saved"])
  }

  @Test func changesOfAFileAwayAreComparedAnewInTheModeOfTheWindow() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    let copied = try #require(fixture.shownRight)
    try await fixture.show("VERSION")

    var options = fixture.controller.comparisonOptions
    options.mode = .exact
    await fixture.controller.switchComparison(to: options)
    try await fixture.show("README.md")

    #expect(fixture.controller.comparisonOptions.mode == .exact)
    #expect(fixture.shownRight == copied)
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == true)
  }

  @Test func changeByAnotherAppWhileTheFileWasAwayIsAskedAboutOnceItShows() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    let copied = try #require(fixture.shownRight)
    try await fixture.show("VERSION")
    try Data("written by another app\n".utf8).write(
      to: fixture.folders.right.appending(path: "README.md"))

    try await fixture.show("README.md")
    await fixture.controller.diskWatch.reloadChangedFiles()

    #expect(fixture.prompts.questions == ["reload changed README.md"])
    #expect(fixture.shownRight == copied)
    #expect(fixture.markedPaths == ["README.md"])
  }

  @Test func savingAFileAwayThatAnotherAppChangedAsks() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    let copied = try #require(fixture.shownRight)
    try await fixture.show("VERSION")
    let other = Data("written by another app\n".utf8)
    try other.write(to: fixture.folders.right.appending(path: "README.md"))
    fixture.prompts.reloadsChangedResult = true

    #expect(!(await fixture.controller.saveChangedFiles()))

    #expect(fixture.prompts.questions == ["reload changed README.md"])
    #expect(try fixture.right("README.md") == other)
    #expect(fixture.markedPaths.isEmpty)
    try await fixture.show("README.md")
    #expect(fixture.shownRight == other)
    #expect(fixture.shownRight != copied)
  }

  /// Goes back to README.md, whose copies the navigator keeps, and waits until the window shows
  /// its headers above empty panes, which it does until the fixture goes, since its reading is
  /// held until then.
  private static func goBackToTheKeptFileUntilItsLinesAreThere(
    _ fixture: Fixture
  ) async throws {
    let index = try #require(fixture.collection.files.firstIndex { $0.path == "README.md" })
    fixture.readings.holdNext()
    fixture.controller.showFile(at: index)
    await fixture.readings.untilHeld()
    try #require(fixture.readings.isHolding)
    while !fixture.controller.waitsForComparison, !Task.isCancelled {
      await Task.yield()
    }
    try #require(fixture.controller.waitsForComparison)
    #expect(fixture.controller.toolbarCount == .waiting)
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == false)
  }

  @Test func saveAndCloseWhileTheKeptFileShowsOnlyItsHeadersWritesItsCopies() async throws {
    let fixture = try await Fixture(waitsForEveryFile: true)
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    try await Self.goBackToTheKeptFileUntilItsLinesAreThere(fixture)

    #expect(fixture.controller.canPerform(.saveAndClose))
    #expect(await fixture.controller.saveAndCloseWindow())

    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(fixture.outcomes == ["saved"])
  }

  @Test func saveInTheSheetWhileTheKeptFileShowsOnlyItsHeadersWritesItsCopies() async throws {
    let fixture = try await Fixture(waitsForEveryFile: true)
    fixture.prompts.unsavedChangesChoice = .save
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    try await Self.goBackToTheKeptFileUntilItsLinesAreThere(fixture)

    #expect(await fixture.controller.closeAskingFirst())

    #expect(fixture.prompts.questions == ["save changes to README.md"])
    #expect(try fixture.right("README.md") == fixture.left("README.md"))
    #expect(fixture.outcomes == ["saved"])
  }

  @Test func failedSavingWhileTheKeptFileShowsOnlyItsHeadersKeepsTheWindow() async throws {
    let fixture = try await Fixture(waitsForEveryFile: true)
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    let readme = fixture.folders.right.appending(path: "README.md")
    let before = try Data(contentsOf: readme)
    try await Self.goBackToTheKeptFileUntilItsLinesAreThere(fixture)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o555], ofItemAtPath: fixture.folders.right.path)
    defer {
      do {
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o755], ofItemAtPath: fixture.folders.right.path)
      } catch {
        Issue.record("Could not make \(fixture.folders.right.path) writable again: \(error)")
      }
    }

    #expect(!(await fixture.controller.saveAndCloseWindow()))

    #expect(fixture.prompts.questions == ["failed saving README.md"])
    #expect(try Data(contentsOf: readme) == before)
    #expect(fixture.outcomes.isEmpty)
    #expect(fixture.controller.hasUnsavedChanges)
  }

  @Test func fileThatWentWithItsCopiesLeavesNothingBehind() async throws {
    let fixture = try await Fixture()
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    try await fixture.show("VERSION")
    #expect(fixture.controller.hasUnsavedChanges)

    for folder in [fixture.folders.left, fixture.folders.right] {
      try FileManager.default.removeItem(at: folder.appending(path: "README.md"))
    }
    await FolderWindowTests.wait(for: fixture.collection) {
      !$0.files.contains { $0.path == "README.md" }
    }

    #expect(!fixture.controller.hasUnsavedChanges)
    #expect(fixture.controller.window?.isDocumentEdited == false)
    #expect(!fixture.controller.canPerform(.save))
    #expect(fixture.markedPaths.isEmpty)
    #expect(await fixture.controller.closeAskingFirst())
    #expect(fixture.prompts.questions.isEmpty)
  }

  @Test func fileLeftForAnotherCountsOnceUntilTheOtherShows() async throws {
    let fixture = try await Fixture()
    fixture.prompts.unsavedChangesChoice = .save
    try await fixture.show("README.md")
    await fixture.copyAllToRight()
    var announcements: [String] = []
    fixture.controller.presentation.announce = { announcements.append($0) }

    let version = try #require(fixture.collection.files.firstIndex { $0.path == "VERSION" })
    fixture.controller.showFile(at: version)

    #expect(fixture.controller.changedSides.changedFileNames == ["README.md"])
    #expect(fixture.markedPaths == ["README.md"])
    #expect(await fixture.controller.closeAskingFirst())
    #expect(fixture.prompts.questions == ["save changes to README.md"])
    #expect(announcements.contains("Saved README.md"))
    #expect(try fixture.right("README.md") == fixture.left("README.md"))
  }

  /// The file with copies in both of its sides: its older side first, which is saved first.
  static let service = "Sources/Orders/OrderService.swift"

  @Test func reloadingOneSideOfAKeptFileKeepsTheCopiesOfTheOther() async throws {
    let fixture = try await Fixture()
    try await fixture.show(Self.service)
    await fixture.copyFirstChange(toRight: true)
    await fixture.copyFirstChange(toRight: false)
    let copiedRight = try #require(fixture.shownRight)
    try await fixture.show("VERSION")
    let written = Data("written by another app\n".utf8)
    try written.write(to: fixture.folders.left.appending(path: Self.service))
    fixture.prompts.reloadsChangedResult = true

    #expect(await !fixture.controller.saveChangedFiles())

    #expect(fixture.prompts.questions == ["reload changed OrderService.swift"])
    #expect(try fixture.left(Self.service) == written)
    #expect(try fixture.right(Self.service) == Data(SampleCollections.orderNew.utf8))
    #expect(fixture.markedPaths == [Self.service])
    try await fixture.show(Self.service)
    let inputs = fixture.controller.presentation.changes.session.inputs
    #expect(inputs.a.bytes == written)
    #expect(inputs.b.bytes == copiedRight)
    #expect(fixture.controller.presentation.headers[.a]?.isEdited == false)
    #expect(fixture.controller.presentation.headers[.b]?.isEdited == true)
  }

  /// Choosing to reload is no consent to write the copies over the file the next time.
  ///
  /// The older side of a file that is not in view is no text any more, so the window keeps the
  /// copies.
  @Test func sideOfAKeptFileThatCannotBeReloadedIsNotSavedOver() async throws {
    let fixture = try await Fixture()
    try await fixture.show(Self.service)
    await fixture.copyFirstChange(toRight: true)
    await fixture.copyFirstChange(toRight: false)
    try await fixture.show("VERSION")
    let binary = Data([0, 1, 2])
    try binary.write(to: fixture.folders.left.appending(path: Self.service))
    fixture.prompts.reloadsChangedResult = true

    #expect(await !fixture.controller.saveChangedFiles())
    #expect(await !fixture.controller.saveChangedFiles())

    #expect(
      fixture.prompts.questions
        == Array(repeating: "reload changed OrderService.swift, no undo", count: 2))
    #expect(try fixture.left(Self.service) == binary)
    #expect(fixture.markedPaths == [Self.service])
  }

  @Test func sideReloadedAfterGoingToAnotherFileWhileSavingIsTheFileOnDisk() async throws {
    let fixture = try await Fixture()
    try await fixture.show(Self.service)
    await fixture.copyFirstChange(toRight: true)
    await fixture.copyFirstChange(toRight: false)
    let copiedLeft = fixture.controller.presentation.changes.session.inputs.a.bytes
    let written = Data("written by another app\n".utf8)
    try Data("left by another app\n".utf8).write(
      to: fixture.folders.left.appending(path: Self.service))
    try written.write(to: fixture.folders.right.appending(path: Self.service))
    let version = try #require(fixture.collection.files.firstIndex { $0.path == "VERSION" })
    // The older side is kept and written; while it is written, the window goes to another file,
    // then the newer side is reloaded.
    fixture.prompts.whileAskingToReloadChangedFile = { [weak fixture] in
      guard let fixture else { return }
      let isFirst = fixture.prompts.questions.count == 1
      fixture.prompts.reloadsChangedResult = !isFirst
      if isFirst {
        Task { fixture.controller.showFile(at: version) }
      }
    }

    #expect(await !fixture.controller.saveChangedFiles())
    await fixture.controller.fileLoad?.value

    #expect(fixture.controller.collectionNavigator?.shownFile?.path == "VERSION")
    #expect(try fixture.left(Self.service) == copiedLeft)
    #expect(try fixture.right(Self.service) == written)
    #expect(fixture.markedPaths.isEmpty)
    #expect(fixture.controller.window?.isDocumentEdited == false)
    try await fixture.show(Self.service)
    #expect(fixture.shownRight == written)
  }

  @Test func copiesKeptWhileTheOtherSideIsComparedAnewAreNotReplaced() async throws {
    let fixture = try await Fixture()
    try await fixture.show(Self.service)
    await fixture.copyFirstChange(toRight: true)
    await fixture.copyFirstChange(toRight: false)
    try await fixture.show("VERSION")
    let navigator = try #require(fixture.controller.collectionNavigator)
    let kept = try #require(navigator.changedFiles[Self.service])
    // What the window keeps once the user went to the file, copied again and went on, while the
    // reloaded side is compared anew.
    let copiedAgain = Data("copied again\n".utf8)
    let newer = ChangedComparison(
      session: try await Session.diff(
        old: kept.session.inputs.a,
        new: SourceFile(bytes: copiedAgain, label: "b", url: kept.session.inputs.b.url)),
      sides: [.a, .b])
    try Data("written by another app\n".utf8).write(
      to: fixture.folders.left.appending(path: Self.service))
    fixture.prompts.reloadsChangedResult = true
    fixture.prompts.whileAskingToReloadChangedFile = {
      Task { navigator.keepChanges(newer, at: Self.service) }
    }

    #expect(await !fixture.controller.saveChangedFiles())

    let changes = try #require(navigator.changedFiles[Self.service])
    #expect(changes.sides == [.a, .b])
    #expect(changes.session.inputs.b.bytes == copiedAgain)
  }
}
