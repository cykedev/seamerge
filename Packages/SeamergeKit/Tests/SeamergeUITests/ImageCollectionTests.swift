import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Images in a window that compares several files: they show in place of the lines, and the text
/// of the next file shows again.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageCollectionTests {
  /// A collection of an image and a text file, in that order.
  private static func collection() throws -> FileCollection {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let image = CollectedFile(
      old: SessionFile(url: old, label: "Images/logo.png"),
      new: SessionFile(url: new, label: "Images/logo.png"),
      difftool: DifftoolContext(
        path: "Images/logo.png", filePosition: FilePosition(number: 1, count: 2)))
    return FileCollection(files: [
      image,
      try SampleCollections.file(
        "notes.txt", old: "one\n", new: "two\n", number: 2, count: 2, in: folder),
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
}
