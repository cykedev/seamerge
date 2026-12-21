import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Draws a commit that moves a folder, as `git difftool --dir-diff` shows it: the files that
/// moved stand under their new folder with the field R, one moved with a change compares its old
/// side with its new one, and one moved without a change says so; in every look and in the
/// smallest window.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct RenamedFilePicturesTests {
  private static let discount = "struct Discount {\n  var percent: Int\n}\n"

  /// The files of the commit, the sides of each moved file in `folder`.
  private static func collection(in folder: URL) throws -> FileCollection {
    let moved = { (name: String, old: String, new: String) throws -> CollectedFile in
      let deleted = try SampleCollections.file(
        "Sources/Orders/\(name)", old: old, new: nil, in: folder)
      let added = try SampleCollections.file(
        "Sources/Checkout/Orders/\(name)", old: nil, new: new, in: folder)
      return CollectedFile(movedFrom: deleted, to: added)
    }
    return FileCollection(files: [
      try moved("OrderService.swift", SampleCollections.orderOld, SampleCollections.orderNew),
      try moved("Order.swift", SampleFolders.order, SampleFolders.order),
      try moved("Discount.swift", Self.discount, Self.discount),
      try SampleCollections.file(
        "README.md", old: "# Orders\n\nPlaces orders.\n",
        new: "# Orders\n\nPlaces and checks out orders.\n", in: folder),
    ])
  }

  private func picture(
    look: Look, selecting name: String, named pictureName: String,
    size: CGSize? = WindowMetrics.defaultContentSize
  ) async throws {
    let collection = try Self.collection(in: try SampleCollections.folder())
    try await Windows.picture(
      collection, look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      size: size, named: pictureName
    ) { controller in
      let index = try #require(
        collection.files.firstIndex { $0.path == "Sources/Checkout/Orders/\(name)" })
      controller.showFile(at: index)
      await controller.fileLoad?.value
    }
  }

  @Test(arguments: Look.all)
  func movedFileWithAChangeIsPicturedBesideTheList(look: Look) async throws {
    try await picture(
      look: look, selecting: "OrderService.swift", named: "renamed-changed-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func movedFileWithoutAChangeIsPictured(look: Look) async throws {
    try await picture(
      look: look, selecting: "Discount.swift", named: "renamed-without-changes-\(look.name)")
  }

  @Test func movedFileIsPicturedInTheSmallestWindow() async throws {
    try await picture(
      look: .light, selecting: "OrderService.swift", named: "renamed-smallest-light", size: nil)
  }
}
