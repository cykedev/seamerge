import AppKit
import FolderCompareTestSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// The window of two folders: it opens before they are compared, lists identical files only on
/// request, says what it found, follows the folders on disk and keeps the selection.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct FolderWindowTests {
  @Test func windowOpensAtOnceSaysItComparesAndShowsTheFirstFileThatDiffers() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = FileCollection(
      comparer: FolderComparer(
        folders: folders.pair, linkFolder: folders.folder.appending(path: "links")))
    let controller = try await Windows.controller(for: collection)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let fileList = try #require(controller.collectionLayout?.fileList)

    #expect(controller.phase.placeholder == .comparing)
    #expect(controller.collectionLayout?.sidebarItem.isCollapsed == false)
    #expect(!controller.canPerform(.nextChange))
    #expect(!controller.canPerform(.nextFile))
    #expect(fileList.statusLine.accessibilityLabel() == "Comparing Files…")
    #expect(controller.window?.title == "Orders 1.0 ↔ Orders 1.1")

    collection.startComparing()
    await collection.waitUntilCompared()
    await controller.fileLoad?.value

    #expect(controller.phase.placeholder == nil)
    #expect(controller.collectionNavigator?.shownFile?.path == "prices.txt")
    #expect(controller.window?.title == "prices.txt")
    #expect(controller.window?.subtitle.contains("File 1 of 6 · Orders 1.0 ↔ Orders 1.1") == true)
    #expect(fileList.statusLine.accessibilityLabel() == "6 of 9 files differ")
    #expect(announcements.first == "prices.txt (Deleted)")
    #expect(announcements.last == "6 of 9 files differ")
    #expect(controller.canPerform(.nextFile))
  }

  /// The files whose change shows without reading them come first, wherever they stand in the
  /// list; the window shows none of them until the first of the list is certain, and then only
  /// that one.
  @Test func firstFileOfTheListShowsOnceItIsCertain() async throws {
    let (controller, collection) = try await Self.folderWindow {
      try await Task.sleep(for: .seconds(600))
    }
    defer { controller.window?.close() }

    collection.take(.listed([try Self.added("z.txt")], waiting: 1))
    #expect(controller.collectionLayout?.fileList.listedFiles.map(\.path) == ["z.txt"])
    #expect(controller.collectionNavigator?.shownFile == nil)
    #expect(controller.phase.placeholder == .comparing)
    collection.take(.compared([try Self.added("a.txt")]))
    #expect(controller.collectionNavigator?.shownFile == nil)
    #expect(controller.firstFileWait.waiting != nil)
    collection.take(.finished)

    #expect(controller.collectionNavigator?.shownFile?.path == "a.txt")
    #expect(controller.collectionLayout?.fileList.tableView.selectedRow == 0)
    #expect(controller.firstFileWait.waiting == nil)
  }

  /// Files that come above those listed first do not push the list down while the window shows
  /// no file yet: it opens with the first file in full view below the heading of its folder.
  @Test func listStandsAtItsTopWhenTheFirstFileShows() async throws {
    let (controller, collection) = try await Self.folderWindow {
      try await Task.sleep(for: .seconds(600))
    }
    defer { controller.window?.close() }
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    let scrollView = try #require(table.enclosingScrollView)

    collection.take(.listed(try (10..<50).map { try Self.added("module1/\($0).txt") }, waiting: 4))
    collection.take(.compared(try (0..<4).map { try Self.added("module0/\($0).txt") }))
    collection.take(.finished)

    #expect(controller.collectionNavigator?.shownFile?.path == "module0/0.txt")
    #expect(table.selectedRow == 1)
    let top = scrollView.contentView.bounds.minY + scrollView.contentInsets.top
    #expect(table.rect(ofRow: 0).minY == top, "The list stands at its top")
  }

  /// A long comparison does not keep the window empty: after a moment it shows the first file
  /// known by then, and stays there.
  @Test func firstFileKnownShowsWhereTheComparisonTakesLong() async throws {
    let (controller, collection) = try await Self.folderWindow {}
    defer { controller.window?.close() }

    collection.take(.listed([try Self.added("z.txt")], waiting: 1))
    while controller.collectionNavigator?.shownFile == nil, !Task.isCancelled {
      await Task.yield()
    }
    collection.take(.compared([try Self.added("a.txt")]))
    collection.take(.finished)

    #expect(controller.collectionNavigator?.shownFile?.path == "z.txt")
  }

  @Test func fileChosenBeforeTheFirstIsCertainStaysInView() async throws {
    let (controller, collection) = try await Self.folderWindow {
      try await Task.sleep(for: .seconds(600))
    }
    defer { controller.window?.close() }

    collection.take(.listed([try Self.added("z.txt")], waiting: 1))
    controller.showFile(at: 0)
    #expect(controller.firstFileWait.waiting == nil)
    collection.take(.compared([try Self.added("a.txt")]))
    collection.take(.finished)

    #expect(controller.collectionNavigator?.shownFile?.path == "z.txt")
  }

  @Test func closingTheWindowBeforeTheFirstFileIsCertainEndsTheWait() async throws {
    let (controller, collection) = try await Self.folderWindow {
      try await Task.sleep(for: .seconds(600))
    }
    collection.take(.listed([try Self.added("z.txt")], waiting: 1))
    let waiting = try #require(controller.firstFileWait.waiting)

    controller.window?.close()

    #expect(waiting.isCancelled)
    #expect(controller.firstFileWait.waiting == nil)
  }

  /// The window of two folders whose files the test hands over itself, which waits for its first
  /// file as `wait` says.
  private static func folderWindow(
    waiting wait: @escaping @MainActor () async throws -> Void
  ) async throws -> (SessionWindowController, FileCollection) {
    let folders = try SampleFolders()
    let collection = FileCollection(
      comparer: FolderComparer(
        folders: folders.pair, linkFolder: folders.folder.appending(path: "links")))
    let controller = try await Windows.controller(for: collection)
    controller.firstFileWait.waitForLimit = wait
    return (controller, collection)
  }

  /// A file at `path` that only the right folder has.
  private static func added(_ path: String) throws -> CollectedFile {
    let folders = try SampleFolders()
    try folders.write(path, left: nil, right: "one\n")
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let pair = try #require(comparer.pairs(at: "").first)
    return comparer.file(for: pair, change: comparer.change(of: pair))
  }

  @Test func sidesOfAFileAreNamedByTheirFoldersAlone() async throws {
    let path = "Sources/Orders/OrderService.swift"
    let folders = try SampleFolders()
    try folders.write(path, left: SampleCollections.orderOld, right: SampleCollections.orderNew)
    let collection = await FileCollection.compared(folders)

    let controller = try await Windows.controller(for: collection)

    let headers = try [Role.a, .b].map { try #require(controller.presentation.headers[$0]) }
    #expect(headers.map(\.headline) == ["Orders 1.0", "Orders 1.1"])
    #expect(headers.map(\.headlineHelp) == [path, path])
    #expect(controller.window?.title == path)
    #expect(
      controller.layout.sourcePanes.map { $0.pane.accessibilityLabel() } == [
        "A, Orders 1.0, \(path), read-only", "B, Orders 1.1, \(path), read-only",
      ])
  }

  /// Names given on the command line, as Mercurial gives them for its two folders, stand in the
  /// headers of every file in place of the names of the folders, and of the window before it
  /// shows a file; the title names the folders as before.
  @Test func sidesOfAFileAreNamedByTheNamesGivenToThem() async throws {
    let folders = try SampleFolders()
    try folders.write("a.txt", left: "one\n", right: "two\n")
    try folders.write("b.txt", left: "three\n", right: "four\n")
    let labels = SideLabels(left: "Last release", right: "Working copy")
    let collection = FileCollection(
      comparer: FolderComparer(
        folders: folders.pair, linkFolder: folders.folder.appending(path: "links")))
    let controller = try await Windows.controller(for: collection, sideLabels: labels)

    #expect(try headlines(of: controller) == ["Last release", "Working copy"])
    #expect(controller.window?.title == "Orders 1.0 ↔ Orders 1.1")

    collection.startComparing()
    await collection.waitUntilCompared()
    await controller.fileLoad?.value
    let first = try #require(controller.collectionNavigator?.shownFile?.path)
    #expect(try headlines(of: controller) == ["Last release", "Working copy"])
    let other = controller.collectionNavigator?.neighborIndex(forward: first == "a.txt")
    controller.showFile(at: try #require(other))
    await controller.fileLoad?.value
    let path = try #require(controller.collectionNavigator?.shownFile?.path)

    #expect(Set([first, path]) == ["a.txt", "b.txt"])
    #expect(try headlines(of: controller) == ["Last release", "Working copy"])
    #expect(controller.window?.title == path)
    #expect(
      controller.layout.sourcePanes.map { $0.pane.accessibilityLabel() } == [
        "A, Last release, \(path), read-only", "B, Working copy, \(path), read-only",
      ])
  }

  /// A side without a name, or with an empty one, keeps the name of its folder; a name given
  /// shows on one line, as a name given for a file does.
  @Test(arguments: [
    (SideLabels(), ["Orders 1.0", "Orders 1.1"]),
    (SideLabels(right: "after"), ["Orders 1.0", "after"]),
    (SideLabels(left: "", right: "after"), ["Orders 1.0", "after"]),
    (SideLabels(left: "line\none\ttwo\u{7}"), ["line one two ", "Orders 1.1"]),
  ])
  func sideWithoutANameIsNamedByItsFolder(labels: SideLabels, expected: [String]) async throws {
    let path = "Sources/Orders/OrderService.swift"
    let folders = try SampleFolders()
    try folders.write(path, left: SampleCollections.orderOld, right: SampleCollections.orderNew)
    let collection = await FileCollection.compared(folders)

    let controller = try await Windows.controller(for: collection, sideLabels: labels)

    #expect(try headlines(of: controller) == expected)
    #expect(controller.window?.title == path)
  }

  /// The headlines of the headers of A and B.
  private func headlines(of controller: SessionWindowController) throws -> [String] {
    try [Role.a, .b].map { try #require(controller.presentation.headers[$0]).headline }
  }

  @Test func progressCountsTheComparedFiles() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let collection = FileCollection(comparer: comparer)
    let controller = try await Windows.controller(for: collection)
    let fileList = try #require(controller.collectionLayout?.fileList)
    let files = comparer.pairs(at: "").map {
      comparer.file(for: $0, change: comparer.change(of: $0))
    }

    collection.take(.listed(Array(files.prefix(3)), waiting: 1_197))

    // The count is written as the user's locale writes numbers.
    #expect(
      fileList.statusLine.accessibilityLabel() == "Comparing 3 of \(1_200.formatted()) Files…")
  }

  @Test func identicalFilesShowOnlyWithShowIdenticalFilesWhichNewWindowsRemember() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let defaults = UserDefaults.privateSuite()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(
      for: collection, settings: UserSettings(defaults: defaults))
    let fileList = try #require(controller.collectionLayout?.fileList)
    let item = NSMenuItem(
      title: "", action: SessionCommand.toggleIdenticalFiles.action, keyEquivalent: "")
    #expect(fileList.listedFiles.count == 6)
    #expect(controller.validateUserInterfaceItem(item))
    #expect(item.state == .off)

    #expect(
      controller.window?.tryToPerform(item.action ?? #selector(NSObject.copy), with: item) == true)

    #expect(fileList.listedFiles.count == 9)
    #expect(controller.validateUserInterfaceItem(item))
    #expect(item.state == .on)
    let next = try await Windows.controller(
      for: await FileCollection.compared(folders), settings: UserSettings(defaults: defaults))
    #expect(next.collectionLayout?.fileList.listedFiles.count == 9)
  }

  @Test func foldersCommandsAreValidOnlyWhereTheyWork() async throws {
    let gitCollection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let gitWindow = try await Windows.controller(for: gitCollection)
    let single = try Windows.controller(for: try await SampleDiffs.greeting())

    #expect(!gitWindow.canPerform(.toggleIdenticalFiles))
    #expect(gitWindow.canPerform(.filterFiles))
    #expect(!single.canPerform(.toggleIdenticalFiles))
    #expect(!single.canPerform(.filterFiles))
    #expect(Keys.of(.filterFiles, in: .diff) == Keys("f", [.shift, .command]))
  }

  @Test func foldersWithTheSameFilesSaySoInPlaceOfTheLines() async throws {
    let folders = try SampleFolders()
    try folders.write("README.md", left: "same\n", right: "same\n")
    let collection = await FileCollection.compared(folders)

    let controller = try await Windows.controller(for: collection)

    #expect(controller.phase.placeholder == .sameFiles)
    #expect(controller.collectionLayout?.fileList.tableView.numberOfRows == 0)
    #expect(
      controller.collectionLayout?.fileList.statusLine.accessibilityLabel()
        == "0 of 1 files differ")
  }

  @Test func changeOnDiskUpdatesTheListAndKeepsTheSelection() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    let readme = try #require(collection.files.firstIndex { $0.path == "README.md" })
    controller.showFile(at: readme)
    await controller.fileLoad?.value
    let table = try #require(controller.collectionLayout?.fileList.tableView)

    try folders.write("Sources/Orders/Invoice.swift", left: nil, right: "struct Invoice {}\n")
    try folders.write("1.1\n", to: folders.left.appending(path: "VERSION"))
    try FileManager.default.removeItem(at: folders.left.appending(path: "prices.txt"))
    await Self.wait(for: collection) {
      $0.files.contains { $0.path == "Sources/Orders/Invoice.swift" }
        && $0.files.first { $0.path == "VERSION" }?.change == .identical
        && !$0.files.contains { $0.path == "prices.txt" }
    }

    let listed = controller.collectionLayout?.fileList.listedFiles.map(\.path) ?? []
    #expect(listed.contains("Sources/Orders/Invoice.swift"))
    #expect(!listed.contains("VERSION"))
    #expect(controller.collectionNavigator?.shownFile?.path == "README.md")
    let selected = table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true)
    #expect(selected?.accessibilityLabel()?.hasPrefix("README.md, ") == true)
  }

  @Test func fileThatWentFromBothFoldersGivesWayToTheNextOne() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    let readme = try #require(collection.files.firstIndex { $0.path == "README.md" })
    controller.showFile(at: readme)
    await controller.fileLoad?.value

    for root in [folders.left, folders.right] {
      try FileManager.default.removeItem(at: root.appending(path: "README.md"))
    }
    await Self.wait(for: collection) { !$0.files.contains { $0.path == "README.md" } }
    await controller.fileLoad?.value

    // The next file of the list, among the files at the top.
    #expect(controller.collectionNavigator?.shownFile?.path == "VERSION")
  }

  /// Thousands of changes at once, as a checkout makes them, are compared away from the main
  /// thread; beyond the limit of changes kept apart, everything is compared again.
  @Test(arguments: [1000, FolderComparisonRun.changeLimit + 1000])
  func thousandsOfChangesComeIntoTheList(count: Int) async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    let generated = folders.right.appending(path: "Generated", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: generated, withIntermediateDirectories: true)

    for index in 0..<count {
      try Data("\(index)\n".utf8).write(to: generated.appending(path: "File\(index).swift"))
    }
    await Self.wait(for: collection) {
      $0.files.count { $0.path.hasPrefix("Generated/") } == count
    }

    #expect(controller.collectionLayout?.fileList.listedFiles.count == 6 + count)
  }

  /// The change on disk comes in as the comparison reports it, handed over by the test, so that
  /// the file read ahead stays read ahead until then, however late the system reports the files
  /// written before.
  @Test func nextFileShowsWhatChangedOnDiskSinceItWasReadAhead() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let collection = FileCollection(comparer: comparer)
    collection.take(.listed(Self.files(of: comparer), waiting: 0))
    collection.take(.finished)
    let controller = try await Windows.controller(for: collection)
    let readme = try #require(collection.files.firstIndex { $0.path == "README.md" })
    controller.showFile(at: readme)
    await controller.fileLoad?.value
    let next = try #require(controller.collectionNavigator?.neighborIndex(forward: true))
    let path = collection.files[next].path
    #expect(
      controller.collectionNavigator?.readFiles.keys.contains(collection.files[next]) == true,
      "Read ahead")

    try folders.write("{\n  \"retries\": 7\n}\n", to: folders.right.appending(path: path))
    collection.take(.replaced(Self.files(of: comparer)))
    controller.showNextFile(nil)
    await controller.fileLoad?.value

    #expect(controller.collectionNavigator?.shownFile?.path == path)
    let right = controller.presentation.changes.session.inputs.b.text
    #expect(right?.contains("7") == true)
  }

  /// A reading that began before a change on disk and ends after it is not kept; this follows
  /// the order of the two without waiting for a reading.
  @Test func readingThatStartedBeforeAChangeOnDiskIsNotKept() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    let navigator = try #require(controller.collectionNavigator)
    let next = try #require(navigator.neighborIndex(forward: true))
    let file = collection.files[next]
    let collected = try await CollectedComparison(
      old: file.old, new: file.new, at: file.path,
      options: ReadingOptions(mode: .windowDefault, ignoreRules: []))
    let generation = navigator.diskGeneration

    collection.take(.replaced(collection.files))
    navigator.keep(collected, of: file, readIn: generation)

    #expect(navigator.readFiles[file] == nil)
    navigator.keep(collected, of: file, readIn: navigator.diskGeneration)
    #expect(navigator.readFiles[file] != nil)
  }

  @Test func fileInViewThatCannotBeReadAnyMoreSaysWhy() async throws {
    let folders = try SampleFolders()
    try folders.write("notes.txt", left: "abc\n", right: "abd\n")
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    #expect(controller.collectionNavigator?.shownFile?.path == "notes.txt")
    #expect(controller.phase.unavailable == nil)

    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: folders.right.appending(path: "notes.txt").path)
    await Self.wait(for: collection) {
      if case .unreadable = $0.files.first?.change { true } else { false }
    }
    await controller.fileLoad?.value

    #expect(controller.phase.unavailable != nil)
  }

  /// The file before the one that went takes its place at once: the first file of the list is
  /// neither announced nor read on the way, and keeps its own place.
  @Test func fileInViewThatWentGivesWayWithoutPassingTheFirstFile() async throws {
    let folders = try SampleFolders()
    for name in ["a.txt", "b.txt", "c.txt"] {
      try folders.write(name, left: "old\n", right: "new\n")
    }
    let old = (0..<4).map { "line \($0)\nkeep \($0)\n" }.joined()
    let new = (0..<4).map { "changed \($0)\nkeep \($0)\n" }.joined()
    try folders.write("d.txt", left: old, right: new)
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let collection = FileCollection(comparer: comparer)
    collection.take(.listed(Self.files(of: comparer), waiting: 0))
    collection.take(.finished)
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    let navigator = try #require(controller.collectionNavigator)
    controller.showFile(at: 3)
    await controller.fileLoad?.value
    controller.presentation.setCurrentBlock(2)
    let placeOfTheFirst = navigator.place(of: collection.files[0])
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    collection.take(.replaced(Array(collection.files.prefix(3))))
    await controller.fileLoad?.value

    #expect(navigator.shownFile?.path == "c.txt")
    #expect(navigator.place(of: collection.files[0]) == placeOfTheFirst)
    #expect(!announcements.contains { $0.contains("a.txt") })
  }

  /// The files of the folders of `comparer` as comparing them now finds them, in the order of
  /// the list.
  static func files(of comparer: FolderComparer) -> [CollectedFile] {
    comparer.pairs(at: "").map { comparer.file(for: $0, change: comparer.change(of: $0)) }
  }

  /// Waits until `condition` holds for `collection`, looking each time the collection changes;
  /// gives up when the test is cancelled.
  static func wait(
    for collection: FileCollection, until condition: (FileCollection) -> Bool
  ) async {
    let (changes, sink) = AsyncStream.makeStream(of: Void.self)
    let window = collection.onChange
    collection.onChange = { change in
      window?(change)
      sink.yield()
    }
    defer { collection.onChange = window }
    var iterator = changes.makeAsyncIterator()
    while !condition(collection) {
      guard await iterator.next() != nil else { return }
    }
  }
}

/// The field at the foot of the sidebar that narrows the list by name or folder.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct FileFilterTests {
  @Test func textMatchesNameOrFolderIgnoringCaseAndDiacritics() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let controller = try await Windows.controller(for: await FileCollection.compared(folders))

    #expect(try listed(after: "readme", in: controller) == ["README.md"])
    #expect(
      try listed(after: "ÖRDERS/", in: controller)
        == ["Sources/Orders/Discount.swift", "Sources/Orders/OrderService.swift"])
    #expect(try listed(after: "", in: controller).count == 6)
  }

  @Test func listWithoutMatchSaysSoAndEscapeEmptiesTheField() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let controller = try await Windows.controller(for: await FileCollection.compared(folders))
    let fileList = try #require(controller.collectionLayout?.fileList)
    let window = try #require(controller.window)

    #expect(try listed(after: "invoice", in: controller).isEmpty)
    #expect(!fileList.emptyLabel.isHidden)
    #expect(fileList.emptyLabel.stringValue == "No Files Match")

    #expect(window.tryToPerform(SessionCommand.filterFiles.action, with: nil))
    let editor = try #require(window.firstResponder as? NSTextView)
    #expect(editor.delegate === fileList.filterField)
    editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))

    #expect(fileList.filterField.stringValue.isEmpty)
    #expect(fileList.listedFiles.count == 6)
    #expect(fileList.emptyLabel.isHidden)
  }

  @Test func nextAndPreviousFileFollowTheFilteredList() async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    let all = collection.files

    _ = try listed(after: "swift", in: controller)
    #expect(
      controller.collectionNavigator?.shownFile?.path == "prices.txt", "The file in view stays")
    controller.showNextFile(nil)
    await controller.fileLoad?.value
    #expect(controller.collectionNavigator?.shownFile?.path == "Sources/Orders/Discount.swift")
    controller.showNextFile(nil)
    await controller.fileLoad?.value

    #expect(controller.collectionNavigator?.shownFile?.path == "Sources/Orders/OrderService.swift")
    #expect(!controller.canPerform(.nextFile))
    #expect(controller.window?.subtitle.contains("File 2 of 2") == true)
    #expect(collection.files == all, "The filter leaves the files of the window as they are")
  }

  @Test func filterNarrowsTheWindowOfARunOfGitAndNextFileFollowsIt() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)

    #expect(
      try listed(after: "orders", in: controller)
        == ["Sources/Orders/OrderService.swift", "Sources/Orders/Discount.swift"])
    #expect(
      controller.collectionNavigator?.shownFile?.path == "README.md", "The file in view stays")
    controller.showNextFile(nil)
    await controller.fileLoad?.value
    #expect(controller.collectionNavigator?.shownFile?.path == "Sources/Orders/OrderService.swift")
    controller.showNextFile(nil)
    await controller.fileLoad?.value

    #expect(controller.collectionNavigator?.shownFile?.path == "Sources/Orders/Discount.swift")
    #expect(!controller.canPerform(.nextFile))
    #expect(controller.window?.subtitle.contains("File 2 of 2") == true)
  }

  @Test func filterFilesShowsAHiddenListAndPutsTheFocusInTheField() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    let layout = try #require(controller.collectionLayout)
    layout.toggleSidebar(nil)
    #expect(layout.sidebarItem.isCollapsed)

    controller.filterFiles(nil)

    #expect(!layout.sidebarItem.isCollapsed)
    let editor = try #require(controller.window?.firstResponder as? NSTextView)
    #expect(editor.delegate === layout.fileList.filterField)
  }

  /// The paths the list shows once `text` is typed into the filter field.
  private func listed(after text: String, in controller: SessionWindowController) throws
    -> [String]
  {
    let fileList = try #require(controller.collectionLayout?.fileList)
    fileList.filterField.stringValue = text
    controller.fileList(fileList, didChangeFilter: text)
    return fileList.listedFiles.map(\.path)
  }
}
