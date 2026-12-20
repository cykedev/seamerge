import AppKit
import Foundation
import MergeModel
import Testing

@testable import SeamergeUI

/// A file with conflict markers in the welcome window: File > Resolve Conflicts in File… with
/// its panel, and a single file from a drop, the Dock, the service or Paste, which opens as a
/// merge if it holds a whole conflict and goes into the sheet as any file otherwise.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ConflictFileWelcomeTests {
  nonisolated static let conflicted = """
    one
    <<<<<<< main
    mine
    =======
    theirs
    >>>>>>> feature
    two

    """

  /// Files of a test: one with a whole conflict, one without markers but with a line of `=` under
  /// a heading, one whose only conflict never closes, and one whose first conflict is whole but
  /// whose second never closes.
  final class Files {
    let samples: SampleFiles
    let conflicted: URL
    let plain: URL
    let broken: URL
    let brokenLater: URL

    init() throws {
      let samples = try SampleFiles()
      let folder = samples.folder
      self.samples = samples
      let write = { (name: String, text: String) throws -> URL in
        let url = folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
      }
      conflicted = try write("story.txt", ConflictFileWelcomeTests.conflicted)
      plain = try write("README.md", "Title\n=======\ntext\n")
      broken = try write("broken.txt", "one\n<<<<<<< main\nmine\n")
      brokenLater = try write(
        "later.txt", ConflictFileWelcomeTests.conflicted + "<<<<<<< main\nmine\n")
    }
  }

  @Test func resolveConflictsInFileOpensTheChosenFileAndRemembersIt() async throws {
    let files = try Files()
    let fixture = try WelcomeFixture()
    fixture.panels.files = [files.conflicted]

    fixture.controller.showResolveConflicts(nil)
    await fixture.opener.nextOpening()
    await fixture.nextClose()

    #expect(fixture.panels.roles == [PanelRecorder.fileToResolve])
    #expect(fixture.opener.opened == [FileComparison(resolvingConflictsIn: files.conflicted)])
    #expect(
      fixture.recentComparisons.comparisons == [
        FileComparison(resolvingConflictsIn: files.conflicted)
      ])
  }

  @Test func fileThatGivesNoSidesSaysWhyOnTheWindowAndIsNotRemembered() async throws {
    let files = try Files()
    let fixture = try WelcomeFixture()
    fixture.panels.files = [files.plain]
    fixture.opener.failure = SessionLoadingError.noConflictMarkers(files.plain)

    fixture.controller.showResolveConflicts(nil)
    await fixture.panels.nextFailure()

    #expect(fixture.panels.failures == ["“README.md” has no conflict markers."])
    #expect(fixture.controller.filesSheet == nil)
    #expect(fixture.window.isVisible)
    #expect(fixture.recentComparisons.comparisons.isEmpty)
  }

  @Test func cancelledPanelOpensNothing() async throws {
    let fixture = try WelcomeFixture()

    fixture.controller.showResolveConflicts(nil)
    await fixture.panels.nextChoice()

    #expect(fixture.opener.opened.isEmpty)
    #expect(fixture.window.isVisible)
  }

  /// The command works while the window can show its panel: a sheet of files gives way.
  @Test func sheetOfFilesGivesWayToThePanel() async throws {
    let files = try Files()
    let fixture = try WelcomeFixture()
    let item = Self.resolveItem
    #expect(fixture.controller.validateUserInterfaceItem(item))

    fixture.controller.showMergeFiles(nil)
    #expect(fixture.controller.validateUserInterfaceItem(item))
    fixture.panels.files = [files.conflicted]
    fixture.controller.showResolveConflicts(nil)
    await fixture.opener.nextOpening()

    #expect(fixture.panels.roles == [PanelRecorder.fileToResolve])
    #expect(fixture.controller.filesSheet == nil)
  }

  /// Another sheet on the window, such as Set Up Git Integration, keeps the command from working.
  @Test func commandDoesNotWorkOverAnotherSheet() async throws {
    let (fixture, _) = try integrationFixture(.kaleidoscope)
    fixture.controller.showWindow(nil)
    await fixture.controller.presentGitIntegration()
    let integration = try #require(fixture.controller.integrationSheet)

    #expect(!fixture.controller.validateUserInterfaceItem(Self.resolveItem))
    integration.cancelOperation(nil)
  }

  /// An item of File > Resolve Conflicts in File….
  private static var resolveItem: NSMenuItem {
    NSMenuItem(
      title: "Resolve Conflicts in File…",
      action: #selector(WelcomeWindowController.showResolveConflicts(_:)), keyEquivalent: "")
  }

  @Test func singleDroppedFileWithAWholeConflictOpensAtOnce() async throws {
    let files = try Files()
    let fixture = try WelcomeFixture()

    #expect(fixture.controller.acceptDrop(DragInTest(files: [files.conflicted]), onto: nil))
    await fixture.controller.conflictCheck?.value

    #expect(fixture.opener.opened == [FileComparison(resolvingConflictsIn: files.conflicted)])
    #expect(fixture.controller.filesSheet == nil)
    #expect(fixture.recentComparisons.comparisons.first?.conflictFile == files.conflicted)
  }

  /// A file without markers, with broken markers, or with markers that break only after the
  /// first conflict goes into the sheet Compare Files, as any single file does.
  @Test func singleDroppedFileWithoutAWholeConflictFillsTheSheet() async throws {
    let files = try Files()
    for file in [files.plain, files.broken, files.brokenLater] {
      let fixture = try WelcomeFixture()
      if file == files.brokenLater {
        fixture.opener.failure = SessionLoadingError.comparisonFailed
      }

      #expect(fixture.controller.acceptDrop(DragInTest(files: [file]), onto: nil))
      await fixture.controller.conflictCheck?.value

      #expect(try fixture.sheet().purpose == .compare, "\(file.lastPathComponent)")
      #expect(try fixture.files() == [file, nil], "\(file.lastPathComponent)")
      #expect(fixture.recentComparisons.comparisons.isEmpty)
    }
  }

  @Test func twoDroppedFilesWithConflictMarkersStayAComparison() async throws {
    let files = try Files()
    let other = files.samples.folder.appending(path: "other.txt")
    try Data(Self.conflicted.utf8).write(to: other)
    let fixture = try WelcomeFixture()

    #expect(fixture.controller.acceptDrop(DragInTest(files: [files.conflicted, other]), onto: nil))
    await fixture.opener.nextOpening()

    let opened = try #require(fixture.opener.opened.first)
    #expect(opened.conflictFile == nil)
    #expect(opened.kind == .diff)
    #expect(Set(opened.files) == [files.conflicted, other])
  }

  /// Two files with conflict markers from the Dock, Open With or Paste stay a comparison.
  @Test func twoFilesFromTheDockWithConflictMarkersStayAComparison() async throws {
    let files = try Files()
    let other = files.samples.folder.appending(path: "other.txt")
    try Data(Self.conflicted.utf8).write(to: other)
    let fixture = try WelcomeFixture()

    #expect(fixture.controller.fill(with: [files.conflicted, other]))
    await fixture.controller.conflictCheck?.value

    #expect(fixture.opener.opened.isEmpty)
    #expect(try fixture.sheet().purpose == .compare)
    #expect(try fixture.files() == [files.conflicted, other])
  }

  /// The Dock, Open With and Paste hand the window files as `fill(with:)` takes them, the service
  /// a single file as `compare(with:)` does.
  @Test func singleFileFromTheDockOrTheServiceOpensAtOnce() async throws {
    let files = try Files()
    let dock = try WelcomeFixture()
    #expect(dock.controller.fill(with: [files.conflicted]))
    await dock.controller.conflictCheck?.value
    #expect(dock.opener.opened == [FileComparison(resolvingConflictsIn: files.conflicted)])

    let service = try WelcomeFixture()
    await service.controller.compare(with: files.conflicted)
    #expect(service.opener.opened == [FileComparison(resolvingConflictsIn: files.conflicted)])

    let plain = try WelcomeFixture()
    await plain.controller.compare(with: files.plain)
    #expect(try plain.files() == [files.plain, nil])
    #expect(plain.opener.opened.isEmpty)
  }

  /// While the user puts files together in a sheet, a file with conflict markers adds to them.
  @Test func fileAddsToTheSheetThatIsShown() async throws {
    let files = try Files()
    let fixture = try WelcomeFixture()
    let first = try files.samples.file("a.txt")

    #expect(fixture.controller.fill(with: [first]))
    #expect(fixture.controller.fill(with: [files.conflicted]))
    await fixture.controller.conflictCheck?.value

    #expect(try fixture.files() == [first, files.conflicted])
    #expect(fixture.opener.opened.isEmpty)
  }

  /// The file is read only away from the main actor and only as far as it may be compared.
  ///
  /// A file larger than the largest input of a comparison counts as one without markers, unread,
  /// and so do a folder and a file that is not there. A file in UTF-16 is read as text.
  @Test func lookingForConflictMarkersReadsWhatACompareReads() async throws {
    let files = try Files()
    let large = files.samples.folder.appending(path: "large.txt")
    try Data(Self.conflicted.utf8).write(to: large)
    let handle = try FileHandle(forWritingTo: large)
    try handle.truncate(atOffset: UInt64(FileComparison.largestFileWithConflicts) + 1)
    try handle.close()
    let utf16 = files.samples.folder.appending(path: "utf16.txt")
    try #require(Self.conflicted.data(using: .utf16)).write(to: utf16)

    #expect(await FileComparison.resolvingConflicts(inFileAt: large) == nil)
    #expect(await FileComparison.resolvingConflicts(inFileAt: files.samples.folder) == nil)
    #expect(
      await FileComparison.resolvingConflicts(
        inFileAt: files.samples.folder.appending(path: "gone.txt")) == nil)
    #expect(await FileComparison.resolvingConflicts(inFileAt: files.plain) == nil)
    #expect(await FileComparison.resolvingConflicts(inFileAt: files.broken) == nil)
    #expect(
      await FileComparison.resolvingConflicts(inFileAt: utf16)
        == FileComparison(resolvingConflictsIn: utf16))
  }

  /// A file with conflict markers is kept among the recent comparisons as a kind of its own, in
  /// an entry that versions which do not know it pass over, and only while it is there.
  @Test func fileWithConflictMarkersIsRememberedAsAKindOfItsOwn() throws {
    let files = try Files()
    let defaults = UserDefaults.privateSuite()
    let recent = RecentComparisons(defaults: defaults)
    let resolved = FileComparison(resolvingConflictsIn: files.conflicted)
    let itself = FileComparison(left: files.conflicted, right: files.conflicted)

    recent.add(itself)
    recent.add(resolved)

    #expect(RecentComparisons(defaults: defaults).comparisons == [resolved, itself])
    #expect(resolved != itself)
    #expect(resolved.kind == .merge)
    #expect(resolved.files == [files.conflicted])
    #expect(resolved.title == "story.txt")
    #expect(resolved.accessibilityTitle == "Resolve the conflicts in story.txt")
    let stored = try #require(defaults.array(forKey: "RecentComparisons") as? [[String: String]])
    #expect(stored.first?["left"] == nil)
    #expect(stored.first?["right"] == nil)

    try FileManager.default.removeItem(at: files.conflicted)
    #expect(recent.comparisons == [])
  }
}
