import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// The window that compares several files: going from file to file, what stays with each file,
/// the list while files come, and what is valid where.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct CollectionWindowTests {
  @Test func nextFileShowsTheFileAfterThisOneAndIsInvalidAtTheEnd() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    let window = try #require(controller.window)
    #expect(!controller.canPerform(.previousFile))
    var titles = [window.title]

    while controller.canPerform(.nextFile) {
      #expect(window.tryToPerform(SessionCommand.nextFile.action, with: nil))
      await controller.fileLoad?.value
      titles.append(window.title)
    }

    // The files at the top come first, then each folder with its files.
    #expect(
      titles == [
        "README.md", "prices.txt", "Sources/Orders/OrderService.swift",
        "Sources/Orders/Discount.swift",
        "Resources/Configuration/Environments/Production/prices-and-discounts-for-every-region.json",
      ])
    #expect(window.subtitle.contains("File 5 of 5"))
    #expect(controller.canPerform(.previousFile))
    #expect(!controller.canPerform(.skipRemainingFiles))
    #expect(Keys.of(.nextFile, in: .diff) == Keys("}", [.command]))
    #expect(
      Keys.of(.previousFile, in: .diff) == Keys("{", [.command]))
  }

  @Test func fileShownWhileUndoBringsBackAComparisonShowsUnderItsOwnName() async throws {
    // A large first file, which takes a while to bring back, and a small second one, which
    // shows sooner.
    let folder = try SampleCollections.folder()
    let lines = (0..<40_000).map { "line \($0)" }
    let large = lines.joined(separator: "\n") + "\n"
    let collection = FileCollection(files: [
      try SampleCollections.file(
        "large.txt", old: large, new: large.replacingOccurrences(of: "line 7", with: "line  7"),
        number: 1, count: 2, in: folder),
      try SampleCollections.file(
        "small.txt", old: "a\n", new: "b\n", number: 2, count: 2, in: folder),
    ])
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    await controller.switchComparison(to: ComparisonOptions(mode: .exact))
    controller.sessionUndoManager.undo()
    let returning = try #require(controller.comparisonSwitcher.bringingBack)

    // The window goes on once the comparison is back.
    controller.showFile(at: 1)
    await returning.value
    await controller.fileLoad?.value
    let file = collection.files[1]
    #expect(controller.window?.title == file.path)
    #expect(controller.presentation.changes.session.inputs.b.label == file.new.label)
    #expect(!controller.sessionUndoManager.canUndo && !controller.sessionUndoManager.canRedo)
  }

  @Test func windowOfOneSessionHasNoFilesToGoTo() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())

    #expect(!controller.canPerform(.nextFile))
    #expect(!controller.canPerform(.previousFile))
    #expect(controller.collectionLayout == nil)
  }

  @Test func fileShownAgainIsWhereTheWindowLeftIt() async throws {
    let folder = try SampleCollections.folder()
    let collection = FileCollection(files: try SampleCollections.commit(in: folder))
    let controller = try await Windows.controller(for: collection)
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    #expect(controller.presentation.changes.blocks.count > 1)
    controller.presentation.jump(to: 1)

    controller.showFile(at: 2)
    await controller.fileLoad?.value
    #expect(controller.presentation.currentBlock == 0)
    controller.showFile(at: 0)
    await controller.fileLoad?.value

    #expect(controller.presentation.currentBlock == 1)
  }

  @Test func changingTheFileLeavesTheFocusWhereItIs() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    let window = try #require(controller.window)
    let focused = window.firstResponder

    controller.showNextFile(nil)
    await controller.fileLoad?.value

    #expect(window.firstResponder === focused)
  }

  @Test func sidebarShowsOnceASecondFileComes() async throws {
    let files = try SampleCollections.many(3, in: try SampleCollections.folder())
    let collection = FileCollection(
      origin: CollectionOrigin(repository: "/repository", run: nil), expectedCount: 3,
      quietPeriod: .seconds(60))
    collection.add(files[0])
    let controller = try await Windows.controller(for: collection)
    let layout = try #require(controller.collectionLayout)
    let toggle = NSMenuItem(
      title: "", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "")
    #expect(layout.sidebarItem.isCollapsed)
    #expect(!layout.validateUserInterfaceItem(toggle))
    #expect(!layout.fileList.statusLine.isHidden)

    collection.add(files[1])

    #expect(!layout.sidebarItem.isCollapsed)
    #expect(layout.validateUserInterfaceItem(toggle))
    #expect(layout.fileList.listedFiles.count == 2)
    #expect(controller.window?.subtitle.contains("File 1 of 3") == true)

    collection.add(files[2])

    #expect(layout.fileList.statusLine.isHidden)
    // The heading of the folder stands above the first file.
    #expect(layout.fileList.tableView.selectedRow == 1)
  }

  @Test func hiddenSidebarStaysHiddenInTheNextWindow() async throws {
    let defaults = UserDefaults.privateSuite()
    let files = try SampleCollections.commit(in: try SampleCollections.folder())
    let first = try await Windows.controller(
      for: FileCollection(files: files), settings: UserSettings(defaults: defaults))
    let layout = try #require(first.collectionLayout)
    #expect(!layout.sidebarItem.isCollapsed)

    layout.toggleSidebar(nil)

    let second = try await Windows.controller(
      for: FileCollection(files: files), settings: UserSettings(defaults: defaults))
    #expect(second.collectionLayout?.sidebarItem.isCollapsed == true)
  }

  /// The list as wide as in a new window for `nil`, or as the user drew it.
  ///
  /// The split view may take the width of the list in a small window for the one the user wants,
  /// as it does where its divider is placed there.
  @Test(arguments: [nil, 180, 300] as [CGFloat?])
  func listTakesItsWidthBackAfterItGaveWayInASmallWindow(drawn: CGFloat?) async throws {
    let controller = try await Windows.controller(
      for: FileCollection(files: try SampleCollections.commit(in: SampleCollections.folder())))
    defer { controller.window?.close() }
    let window = try #require(controller.window)
    let layout = try #require(controller.collectionLayout)
    let width = { () -> CGFloat in
      window.layoutIfNeeded()
      return layout.splitView.arrangedSubviews[0].frame.width
    }
    if let drawn {
      layout.splitView.setPosition(drawn, ofDividerAt: 0)
    }
    let before = width()
    #expect(before == drawn ?? WindowMetrics.sidebarWidth)

    window.setContentSize(window.contentMinSize)
    let small = width()
    #expect(small < before)
    controller.showFile(at: 1)
    await controller.fileLoad?.value
    layout.splitView.setPosition(small, ofDividerAt: 0)
    #expect(width() == small)

    // Little by little, as the user draws the window: never wider than the panes leave it.
    for step in stride(from: window.contentMinSize.width, through: 1280, by: 40) {
      window.setContentSize(CGSize(width: step, height: 800))
      let room = step - layout.minimumContentWidth
      #expect(width() == min(before, room), "at \(step)")
    }
  }

  @Test func widthThatTheUserGivesTheListStays() async throws {
    let controller = try await Windows.controller(
      for: FileCollection(files: try SampleCollections.commit(in: SampleCollections.folder())))
    defer { controller.window?.close() }
    let window = try #require(controller.window)
    let layout = try #require(controller.collectionLayout)
    let draw = { (width: CGFloat) -> CGFloat in
      layout.splitView.setPosition(width, ofDividerAt: 0)
      window.layoutIfNeeded()
      return layout.splitView.arrangedSubviews[0].frame.width
    }
    let resize = { (width: CGFloat) -> CGFloat in
      window.setContentSize(CGSize(width: width, height: 600))
      window.layoutIfNeeded()
      return layout.splitView.arrangedSubviews[0].frame.width
    }
    _ = resize(1000)
    #expect(draw(300) == 300)
    #expect(resize(1200) == 300)
    // Narrower again, in a window that has room and in one that has just enough.
    #expect(draw(170) == 170)
    #expect(resize(1300) == 170)
    #expect(resize(820) == 170)
    #expect(resize(1300) == 170)
  }

  /// A list that the user collapsed with the divider comes back as wide as it was before, also
  /// after it gave way in a small window.
  @Test func collapsingTheListWithTheDividerKeepsItsWidth() async throws {
    let controller = try await Windows.controller(
      for: FileCollection(files: try SampleCollections.commit(in: SampleCollections.folder())))
    defer { controller.window?.close() }
    let window = try #require(controller.window)
    let layout = try #require(controller.collectionLayout)
    let resize = { (size: CGSize) in
      window.setContentSize(size)
      window.layoutIfNeeded()
    }
    layout.splitView.setPosition(300, ofDividerAt: 0)
    controller.endEvent()

    // The divider passes the narrow widths on its way.
    for position in [240, 170, 0] as [CGFloat] {
      layout.splitView.setPosition(position, ofDividerAt: 0)
    }
    controller.endEvent()
    try #require(layout.sidebarItem.isCollapsed)
    layout.sidebarItem.isCollapsed = false
    window.layoutIfNeeded()

    // A small window whose list the split view takes to be as wide as wanted.
    resize(window.contentMinSize)
    layout.splitView.setPosition(WindowMetrics.minimumSidebarWidth, ofDividerAt: 0)
    controller.endEvent()
    resize(WindowMetrics.defaultContentSize)
    #expect(layout.splitView.arrangedSubviews[0].frame.width == 300)
  }

  @Test func rowsNameTheFileItsFolderAndWhatHappened() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    let table = try #require(controller.collectionLayout?.fileList.tableView)

    let labels = (0..<table.numberOfRows).map {
      table.view(atColumn: 0, row: $0, makeIfNecessary: true)?.accessibilityLabel() ?? ""
    }

    #expect(labels.contains("Discount.swift, Sources/Orders, Added"))
    #expect(labels.contains("prices.txt, Deleted"))
    #expect(labels.contains("README.md, Modified"))
  }

  @Test func fileThatIsNotTextShowsItsBytesAndTheNextOneItsLines() async throws {
    let folder = try SampleCollections.folder()
    var files = try SampleCollections.commit(in: folder)
    let binary = folder.appending(path: "logo.png")
    try Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]).write(to: binary)
    files[1] = CollectedFile(
      old: SessionFile(url: URL(filePath: "/dev/null"), label: "logo.png"),
      new: SessionFile(url: binary, label: "logo.png"),
      difftool: .init(path: "logo.png", filePosition: .init(number: 2, count: 5)))
    let controller = try await Windows.controller(for: FileCollection(files: files))

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(controller.phase.hex != nil)
    #expect(controller.canPerform(.nextFile))
    controller.showFile(at: 2)
    await controller.fileLoad?.value

    #expect(controller.phase.hex == nil)
    #expect(controller.layout.sourcePanes.allSatisfy { !$0.pane.isHidden })
  }
  /// A file shows fewer changes than when the window last showed it, as after another comparison
  /// mode, and its lines are laid out otherwise: its current change is one that it still has.
  @Test func fileWithFewerChangesSinceComesBackAtAChangeItHas() async throws {
    let folder = try SampleCollections.folder()
    let old = (0..<10).map { "line \($0)\nkeep \($0)\n" }.joined()
    let new = (0..<10).map { $0 < 3 ? "changed \($0)\nkeep \($0)\n" : "line  \($0)\nkeep \($0)\n" }
      .joined()
    let files = [
      try SampleCollections.file("Spaces.txt", old: old, new: new, number: 1, count: 2, in: folder),
      try SampleCollections.file(
        "Other.txt", old: "a\n", new: "b\n", number: 2, count: 2, in: folder),
    ]
    let controller = try await Windows.controller(for: FileCollection(files: files))
    defer { controller.window?.close() }
    await controller.switchComparison(to: ComparisonOptions(mode: .exact))
    #expect(controller.presentation.changes.blocks.count == 10)
    controller.presentation.setCurrentBlock(8)
    let arrangement = controller.presentation.lineArrangement

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    await controller.switchComparison(to: ComparisonOptions(mode: .ignoreWhitespaceAmount))
    controller.show(arrangement == .aligned ? .connected : .aligned)
    controller.showFile(at: 0)
    await controller.fileLoad?.value

    #expect(controller.presentation.changes.blocks.count == 3)
    #expect(controller.presentation.currentBlock == 2)
  }
  /// The next file was read ahead before it changed on disk, and no watcher saw the change, as
  /// the window began to watch it only once it showed it: it looks at the file at once and
  /// shows what it holds now.
  @Test func fileChangedOnDiskSinceItWasReadAheadShowsWhatItHoldsNow() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let next = collection.files[1]
    #expect(controller.collectionNavigator?.readFiles[next] != nil, "Read ahead")
    try Data("struct Discount {}\n".utf8).write(to: next.new.url, options: .atomic)

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    // Only the look the window takes as it shows the file can find the change; whether that
    // look is still under way at this point depends on the machine, so only its end is tested.
    let shownText = { controller.presentation.changes.session.inputs.b.text }
    try await Polling.until(
      { shownText() == "struct Discount {}\n" },
      remaining: "the text on disk in place of \(shownText().debugDescription)")

    #expect(shownText() == "struct Discount {}\n")
  }

  /// The file in view was reloaded after it changed on disk; coming back to it from another
  /// file shows it as reloaded, not as the window first read it.
  @Test func fileReloadedAfterAChangeOnDiskComesBackAsReloaded() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let first = collection.files[0]
    #expect(controller.collectionNavigator?.readFiles[first] != nil, "Read")
    try Data("struct OrderService {}\n".utf8).write(to: first.new.url, options: .atomic)
    await controller.diskWatch.reloadChangedFiles()
    let shownText = { controller.presentation.changes.session.inputs.b.text }
    #expect(shownText() == "struct OrderService {}\n")

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value

    #expect(shownText() == "struct OrderService {}\n")
  }
}
