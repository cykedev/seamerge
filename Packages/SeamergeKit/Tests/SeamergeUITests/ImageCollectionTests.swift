import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Images in a window that compares several files: they show in place of the lines, the text of
/// the next file shows again, and SVG files follow Show as Image across the files.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageCollectionTests {
  /// A collection of an image, a text file and an SVG document, in that order.
  private static func collection() throws -> FileCollection {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let image = CollectedFile(
      old: SessionFile(url: old, label: "Images/logo.png"),
      new: SessionFile(url: new, label: "Images/logo.png"),
      difftool: DifftoolContext(
        path: "Images/logo.png", filePosition: FilePosition(number: 1, count: 3)))
    return FileCollection(files: [
      image,
      try SampleCollections.file(
        "notes.txt", old: "one\n", new: "two\n", number: 2, count: 3, in: folder),
      try SampleCollections.file(
        "Icons/dot.svg", old: SampleImages.svg(color: "#3366cc"),
        new: SampleImages.svg(color: "#cc3366"), number: 3, count: 3, in: folder),
    ])
  }

  @Test func imagesAndLinesShowInTurnAsTheWindowGoesFromFileToFile() async throws {
    let controller = try await Windows.controller(for: try Self.collection())
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    #expect(controller.window?.title == "Images/logo.png")
    let images = try #require(controller.phase.images)
    #expect(images.panes[.a]?.window === controller.window)
    #expect(controller.presentation.headers[.b]?.imageSummary == "64 × 48 · PNG")
    await images.waitForComparison()
    #expect(controller.window?.subtitle.hasPrefix("1 change") == true)
    #expect(controller.canPerform(.zoomIn))

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(controller.window?.title == "notes.txt")
    #expect(controller.phase.images == nil)
    #expect(images.panes[.a]?.window == nil)
    #expect(controller.layout.sourcePanes.allSatisfy { !$0.pane.isHidden })
    #expect(controller.presentation.headers[.b]?.imageSummary == nil)
    #expect(controller.canPerform(.find))

    controller.showFile(at: 0)
    await controller.fileLoad?.value
    #expect(controller.phase.images != nil)
    #expect(controller.presentation.headers[.a]?.imageSummary == "64 × 48 · PNG")
  }

  @Test func showAsImageDrawsEverySVGFileOfTheWindow() async throws {
    let controller = try await Windows.controller(for: try Self.collection())
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 2)
    await controller.fileLoad?.value
    #expect(controller.phase.images == nil)
    controller.toggleImageView(nil)
    await controller.imageDisplay.drawing?.value
    #expect(controller.phase.images?.sides.new?.isDrawing == true)

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(controller.phase.images == nil)
    #expect(!controller.canPerform(.showAsImage))
    controller.showFile(at: 2)
    await controller.fileLoad?.value
    await controller.imageDisplay.drawing?.value
    #expect(controller.phase.images?.sides.new?.isDrawing == true)
  }

  @Test func imagesThatTheWindowLeavesStopAndImagesComparedOnceAreNotComparedAgain() async throws {
    let controller = try await Windows.controller(for: try Self.collection())
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let first = try #require(controller.phase.images)
    await first.waitForComparison()

    controller.showFile(at: 1)
    await controller.fileLoad?.value
    #expect(first.isClosed)

    controller.showFile(at: 0)
    await controller.fileLoad?.value
    let again = try #require(controller.phase.images)
    #expect(again !== first)
    // The outcome is there before any comparison could have run.
    #expect(again.outcome == first.outcome)
    #expect(controller.window?.subtitle.hasPrefix("1 change") == true)
  }

  @Test func svgFileWithCopiedChangesStaysTextUntilItIsSaved() async throws {
    let folders = try SampleFolders()
    try folders.write(
      "dot.svg", left: SampleImages.svg(color: "#3366cc"), right: SampleImages.svg(color: "#cc3366")
    )
    try folders.write(
      "ring.svg", left: SampleImages.svg(color: "#000000"),
      right: SampleImages.svg(color: "#ffffff"))
    let collection = await FileCollection.compared(folders)
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    func show(_ path: String) async throws {
      controller.showFile(at: try #require(collection.files.firstIndex { $0.path == path }))
      await controller.fileLoad?.value
      await controller.imageDisplay.drawing?.value
    }
    try await show("dot.svg")
    controller.copyAllChangesToRight(nil)
    await controller.comparisonSwitcher.copying?.value
    #expect(controller.hasUnsavedChanges)
    #expect(!controller.canPerform(.showAsImage))

    try await show("ring.svg")
    controller.toggleImageView(nil)
    await controller.imageDisplay.drawing?.value
    #expect(controller.phase.images != nil)

    // Every SVG file shows as an image now, but not one whose changes an image would hide.
    try await show("dot.svg")
    #expect(controller.phase.images == nil)
    #expect(controller.changedSides.shownChanges != nil)
    #expect(controller.hasUnsavedChanges)

    #expect(await controller.saveChangedFiles())
    #expect(controller.canPerform(.showAsImage))
  }
}
