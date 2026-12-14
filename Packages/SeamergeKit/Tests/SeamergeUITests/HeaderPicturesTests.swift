import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Draws the headers of the panes in the smallest window with the longest names: a file of a
/// commit and a file of two folders, whose sides share a path, and two files of different long
/// names, whose names stay in the headers.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct HeaderPicturesTests {
  private static let longPath =
    "Resources/Configuration/Environments/Production/prices-and-discounts-for-every-region.json"

  @Test(arguments: [Look.light, .dark])
  func fileOfACommitIsPicturedInTheSmallestWindow(look: Look) async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let index = try #require(collection.files.firstIndex { $0.path == Self.longPath })
    try await Windows.picture(
      collection, look: look, size: nil, named: "headers-collection-smallest-\(look.name)"
    ) { controller in
      controller.showFile(at: index)
      await controller.fileLoad?.value
    }
  }

  @Test(arguments: [Look.light, .dark])
  func fileOfTwoFoldersIsPicturedInTheSmallestWindow(look: Look) async throws {
    let folders = try SampleFolders(
      left: "Orders Service Release Candidate (Before Review)",
      right: "Orders Service Release Candidate (After Review)")
    try folders.write(
      Self.longPath, left: "{\n  \"retries\": 3\n}\n", right: "{\n  \"retries\": 5\n}\n")
    let collection = await FileCollection.compared(folders)
    try await Windows.picture(
      collection, look: look, size: nil, named: "headers-folders-smallest-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func filesOfDifferentLongNamesArePicturedInTheSmallestWindow(look: Look) async throws {
    let session = try await Session.diff(
      old: SourceFile(
        bytes: Data(SampleDiffs.greetingOld.utf8),
        label: "prices-and-discounts-for-every-region-before-the-review.json"),
      new: SourceFile(
        bytes: Data(SampleDiffs.greetingNew.utf8),
        label: "prices-and-discounts-for-every-region-after-the-review.json"),
      mode: .windowDefault)
    try Windows.picture(
      session, context: SessionContext(), look: look, size: nil,
      named: "headers-different-names-smallest-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func fileFromGitIsPicturedInTheSmallestWindow(look: Look) async throws {
    let session = try await Session.diff(
      old: SourceFile(bytes: Data(SampleDiffs.greetingOld.utf8), label: Self.longPath),
      new: SourceFile(bytes: Data(SampleDiffs.greetingNew.utf8), label: Self.longPath),
      mode: .windowDefault)
    let context = SessionContext(
      difftool: DifftoolContext(path: Self.longPath, leftRole: .before, rightRole: .workingCopy))
    try Windows.picture(
      session, context: context, look: look, size: nil,
      named: "headers-diff-smallest-\(look.name)")
  }
}
