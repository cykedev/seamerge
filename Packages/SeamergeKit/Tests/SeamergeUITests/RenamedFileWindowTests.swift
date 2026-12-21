import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// A file that moved stands once in the list, at its new path with the field R, says the path it
/// had to VoiceOver and in its help tag, and compares its old side with its new one.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct RenamedFileWindowTests {
  private static let oldPath = "Sources/Legacy/Invoice.swift"
  private static let newPath = "Sources/Billing/Invoice.swift"

  @Test func movedFileStandsOnceUnderItsNewFolderWithRAndThePathItHad() async throws {
    let folders = try SampleFolders()
    let collection = try await Self.compareWithAMovedFile(folders)
    let controller = try await Windows.controller(for: collection)
    let fileList = try #require(controller.collectionLayout?.fileList)

    #expect(
      fileList.listedFiles.map(\.path).filter { $0.hasSuffix("Invoice.swift") } == [
        Self.newPath
      ])
    let table = fileList.tableView
    let cell = try #require(
      (0..<table.numberOfRows).lazy.compactMap {
        table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? FileListCell
      }.first { $0.name.stringValue == "Invoice.swift" })
    #expect(cell.statusField.letter == "R")
    #expect(
      cell.accessibilityLabel()
        == "Invoice.swift, Sources/Billing, Renamed from Sources/Legacy/Invoice.swift")
    #expect(
      cell.toolTip
        == "Sources/Billing/Invoice.swift (Renamed from Sources/Legacy/Invoice.swift)")
    #expect(fileList.statusLine.accessibilityLabel() == "7 of 10 files differ")
  }

  @Test func nextFileReachesTheMovedFileWhichComparesItsOldSideWithItsNewOne() async throws {
    let folders = try SampleFolders()
    let collection = try await Self.compareWithAMovedFile(folders)
    let controller = try await Windows.controller(for: collection)
    await controller.fileLoad?.value
    let listed = try #require(controller.collectionLayout?.fileList.listedFiles.map(\.path))
    let position = try #require(listed.firstIndex(of: Self.newPath)) + 1

    while controller.collectionNavigator?.shownFile?.path != Self.newPath,
      controller.canPerform(.nextFile)
    {
      controller.showNextFile(nil)
      await controller.fileLoad?.value
    }

    #expect(controller.collectionNavigator?.shownFile?.path == Self.newPath)
    #expect(controller.window?.title == Self.newPath)
    let subtitle = controller.window?.subtitle ?? ""
    #expect(subtitle.hasPrefix("Renamed without changes"), "\(subtitle)")
    #expect(subtitle.contains("File \(position) of \(listed.count)"), "\(subtitle)")
    let headers = try [Role.a, .b].map { try #require(controller.presentation.headers[$0]) }
    #expect(headers.map(\.name) == [Self.oldPath, Self.newPath])
  }

  @Test func movedFileWithAChangeSaysItsChanges() async throws {
    let folders = try SampleFolders()
    let collection = FileCollection(files: [
      try Self.renamed(
        in: folders, old: "struct Invoice {}\n", new: "struct Invoice { var total = 0 }\n")
    ])
    let controller = try await Windows.controller(for: collection)
    await controller.fileLoad?.value

    #expect(controller.collectionLayout?.hasList == false, "One file from Git has no list")
    let subtitle = controller.window?.subtitle ?? ""
    #expect(subtitle.hasPrefix("1 change"), "\(subtitle)")
    #expect(controller.presentation.headers[.a]?.name == Self.oldPath)
  }

  /// The filter finds the file by the path it had and by its new one, and a filter that finds no
  /// file leaves the window as it is.
  @Test func filterFindsTheMovedFileByItsOldAndItsNewPath() async throws {
    let folders = try SampleFolders()
    let collection = try await Self.compareWithAMovedFile(folders)
    let controller = try await Windows.controller(for: collection)
    await controller.fileLoad?.value
    let shown = controller.collectionNavigator?.shownFile?.path

    #expect(try listed(after: "legacy", in: controller) == [Self.newPath])
    #expect(try listed(after: "billing/inv", in: controller) == [Self.newPath])
    #expect(try listed(after: "Invoice", in: controller) == [Self.newPath])
    #expect(try listed(after: "nothing like it", in: controller).isEmpty)
    #expect(controller.collectionNavigator?.shownFile?.path == shown)
  }

  /// While the folders are compared, the file that moved shows as deleted and added; the file
  /// in view, either of them, becomes the renamed file once they are paired, its old side against
  /// its new one.
  @Test(arguments: ["Sources/Legacy/Invoice.swift", "Sources/Billing/Invoice.swift"])
  func fileInViewBecomesTheRenamedFileOnceTheFilesArePaired(shownPath: String) async throws {
    let folders = try SampleFolders()
    try folders.fillWithProject()
    try folders.write(Self.oldPath, left: "struct Invoice {}\n", right: nil)
    try folders.write(Self.newPath, left: nil, right: "struct Invoice {}\n")
    let comparer = FolderComparer(
      folders: folders.pair, linkFolder: folders.folder.appending(path: "links"))
    let unpaired = FolderWindowTests.files(of: comparer)
    let collection = FileCollection(comparer: comparer)
    collection.take(.listed(unpaired, waiting: 0))
    let controller = try await Windows.controller(for: collection)
    controller.showFile(at: try #require(collection.files.firstIndex { $0.path == shownPath }))
    await controller.fileLoad?.value

    collection.take(.replaced(comparer.pairingRenames(in: unpaired)))
    collection.take(.finished)
    await controller.fileLoad?.value

    let shown = controller.collectionNavigator?.shownFile
    #expect(shown?.path == Self.newPath)
    #expect(shown?.change == .renamed(from: Self.oldPath))
    let headers = try [Role.a, .b].map { try #require(controller.presentation.headers[$0]) }
    #expect(headers.map(\.name) == [Self.oldPath, Self.newPath])
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    let selected = table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true)
    #expect(selected?.accessibilityLabel()?.hasPrefix("Invoice.swift, Sources/Billing, ") == true)
  }

  @Test func imageThatMovedWithoutAChangeSaysSo() async throws {
    let folder = try SampleImages.folder()
    let (old, _) = try SampleImages.pair(in: folder)
    let new = folder.appending(path: "moved.png")
    try FileManager.default.copyItem(at: old, to: new)
    let deleted = CollectedFile(
      old: SessionFile(url: old, label: "Images/logo.png"),
      new: SessionFile(url: URL(filePath: "/dev/null"), label: "Images/logo.png"),
      difftool: DifftoolContext(path: "Images/logo.png"))
    let added = CollectedFile(
      old: SessionFile(url: URL(filePath: "/dev/null"), label: "Art/logo.png"),
      new: SessionFile(url: new, label: "Art/logo.png"),
      difftool: DifftoolContext(path: "Art/logo.png"))
    let controller = try await Windows.controller(
      for: FileCollection(files: [CollectedFile(movedFrom: deleted, to: added)]))
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    let images = try #require(controller.phase.images)

    await images.waitForComparison()

    let subtitle = controller.window?.subtitle ?? ""
    #expect(subtitle.hasPrefix("Renamed without changes"), "\(subtitle)")
  }

  @Test func patchDeletesTheMovedFileAtItsOldPathAndAddsItAtItsNewOne() async throws {
    let folders = try SampleFolders()
    let collection = FileCollection(files: [
      try Self.renamed(in: folders, old: "one\ntwo\n", new: "one\n2\n")
    ])
    let controller = try await Windows.controller(for: collection)

    let patch = try await controller.patchContent.data()

    let text = String(decoding: patch, as: UTF8.self)
    let deletion = try #require(text.range(of: "--- a/\(Self.oldPath)\n+++ /dev/null\n"))
    let addition = try #require(text.range(of: "--- /dev/null\n+++ b/\(Self.newPath)\n"))
    #expect(deletion.upperBound <= addition.lowerBound)
    let applied = try await PatchApplication.apply(
      patch, to: [Self.oldPath: Data("one\ntwo\n".utf8)], with: .git)
    #expect(applied == [Self.newPath: Data("one\n2\n".utf8)])
  }

  /// `folders` filled with the files of a small project, and a file that moved from
  /// `Sources/Legacy` to `Sources/Billing` without a change, compared.
  private static func compareWithAMovedFile(
    _ folders: borrowing SampleFolders
  ) async throws -> FileCollection {
    try folders.fillWithProject()
    try folders.write(oldPath, left: "struct Invoice {}\n", right: nil)
    try folders.write(newPath, left: nil, right: "struct Invoice {}\n")
    let collection = await FileCollection.compared(folders)
    try #require(collection.files.contains { $0.change == .renamed(from: oldPath) })
    return collection
  }

  /// A file of a run of Git that moved from `oldPath`, holding `old`, to `newPath`, holding
  /// `new`, as the cache keeps a file renamed in the index.
  private static func renamed(
    in folders: borrowing SampleFolders, old: String, new: String
  ) throws -> CollectedFile {
    let oldFile = folders.left.appending(path: "Invoice.swift")
    let newFile = folders.right.appending(path: newPath)
    try folders.write(old, to: oldFile)
    try folders.write(new, to: newFile)
    let deleted = CollectedFile(
      old: SessionFile(url: oldFile, label: oldPath),
      new: SessionFile(url: URL(filePath: "/dev/null"), label: oldPath),
      difftool: DifftoolContext(path: oldPath))
    let added = CollectedFile(
      old: SessionFile(url: URL(filePath: "/dev/null"), label: newPath),
      new: SessionFile(url: newFile, label: newPath), difftool: DifftoolContext(path: newPath))
    return CollectedFile(movedFrom: deleted, to: added)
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
