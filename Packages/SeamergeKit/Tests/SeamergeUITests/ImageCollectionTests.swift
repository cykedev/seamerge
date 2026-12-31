import AppKit
import FolderCompareTestSupport
import GitSupport
import ImageCompare
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Images in a window that compares several files: they show in place of the lines, the text of
/// the next file shows again, and SVG files follow Show As > Image across the files.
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

  /// The pixels of the images left are compared to the end, but tell nothing of the next images.
  @Test func comparisonOfTheImagesLeftDoesNotCountForTheNextOnes() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let files = [(old, new), (old, old)].enumerated().map { index, urls in
      CollectedFile(
        old: SessionFile(url: urls.0, label: "\(index).png"),
        new: SessionFile(url: urls.1, label: "\(index).png"),
        difftool: DifftoolContext(
          path: "\(index).png", filePosition: FilePosition(number: index + 1, count: 2)))
    }
    let readings = ReadingHold()
    let controller = try await Windows.controller(
      for: FileCollection(files: files), readFile: readings.readFile)
    defer { controller.window?.close() }
    controller.fileWait = 3600
    await controller.fileLoad?.value
    let images = try #require(controller.phase.images)

    readings.holdNext()
    defer { readings.release() }
    controller.showFile(at: 1)
    await readings.untilHeld()
    let left = try #require(controller.phase.images)
    try #require(left === images)
    await left.waitForComparison()
    controller.imagePanesDidCompare(left)

    let navigator = try #require(controller.collectionNavigator)
    #expect(left.exactComparison != nil)
    #expect(navigator.readFiles[files[1]] != nil)
    #expect(navigator.readFiles[files[1]]?.imageComparison == nil)
  }

  @Test func showAsImageDrawsEverySVGFileOfTheWindow() async throws {
    let controller = try await Windows.controller(for: try Self.collection())
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    controller.showFile(at: 2)
    await controller.fileLoad?.value
    #expect(controller.phase.images == nil)
    controller.showAsImage(nil)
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

  /// The tolerance of the window holds for the next image, compared anew, and for an image it
  /// shows again from the comparison it kept.
  @Test func toleranceHoldsForEveryImageOfTheWindow() async throws {
    let folder = try SampleImages.folder()
    func image(_ name: String, edited: Bool) throws -> URL {
      try SampleImages.write(width: 160, height: 120, named: name, in: folder) {
        let gray = edited ? 0.86 : 0.85
        $0.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        if edited {
          $0.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1))
          // The origin lies at the bottom left: 120 - 40 - 16.
          $0.fill(CGRect(x: 48, y: 64, width: 16, height: 16))
        }
      }
    }
    func file(_ name: String, number: Int) throws -> CollectedFile {
      CollectedFile(
        old: SessionFile(url: try image("old-\(name)", edited: false), label: name),
        new: SessionFile(url: try image("new-\(name)", edited: true), label: name),
        difftool: DifftoolContext(path: name, filePosition: FilePosition(number: number, count: 2)))
    }
    let controller = try await Windows.controller(
      for: FileCollection(files: [try file("a.png", number: 1), try file("b.png", number: 2)]),
      settings: .exactImages())
    defer { controller.window?.close() }
    await controller.fileLoad?.value
    let edit = [PixelRect(x: 48, y: 40, width: 16, height: 16)]
    func shownAreas(ofFile index: Int) async throws -> [PixelRect]? {
      controller.showFile(at: index)
      await controller.fileLoad?.value
      let images = try #require(controller.phase.images)
      await images.waitForComparison()
      await images.waitForTolerance()
      return images.changes?.areas
    }
    #expect(try await shownAreas(ofFile: 0) == [PixelRect(x: 0, y: 0, width: 160, height: 120)])
    controller.increaseTolerance(nil)
    controller.increaseTolerance(nil)
    await controller.phase.images?.waitForTolerance()
    #expect(controller.phase.images?.changes?.areas == edit)

    // Compared anew, with the tolerance of the window.
    #expect(try await shownAreas(ofFile: 1) == edit)
    // Shown again from the exact comparison the window kept.
    #expect(try await shownAreas(ofFile: 0) == edit)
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
    controller.showAsImage(nil)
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
