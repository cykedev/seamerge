import Foundation
import MergeModel
import SessionStorage
import Testing

@testable import SeamergeUI

/// Reading the files of a session: in the mode of the window, and with an error that names the
/// file to blame.
struct SessionLoadingTests {
  @Test func mergeIsComparedInTheModeItIsGiven() async throws {
    let files = try SampleFiles()
    let session = try await Session.loadMerge(
      base: SessionFile(url: try files.file("base.txt"), label: "base"),
      a: SessionFile(url: try files.file("a.txt"), label: "a"),
      b: SessionFile(url: try files.file("b.txt"), label: "b"), mode: .ignoreAllWhitespace)

    #expect(session.kind == .merge)
    #expect(session.options.mode == .ignoreAllWhitespace)
  }

  @Test func fileThatIsNotTextIsNamed() async throws {
    let files = try SampleFiles()
    let image = files.folder.appending(path: "image.png")
    try Data([0, 1, 2, 0, 80, 78, 71]).write(to: image)

    await #expect(throws: SessionLoadingError.binaryFile(image)) {
      try await Session.loadMerge(
        base: nil, a: SessionFile(url: try files.file("a.txt"), label: "a"),
        b: SessionFile(url: image, label: "b"), mode: .windowDefault)
    }
    let error = SessionLoadingError.binaryFile(image)
    #expect(error.errorDescription == "“image.png” isn’t a text file.")
    #expect(error.recoverySuggestion == "Merging and copying changes work with text only.")
  }

  @Test func fileThatCannotBeReadIsNamedWithTheNextStep() async throws {
    let files = try SampleFiles()
    let missing = files.folder.appending(path: "missing.txt")

    await #expect(throws: SessionLoadingError.unreadableFile(missing)) {
      try await Session.loadMerge(
        base: SessionFile(url: missing, label: "base"),
        a: SessionFile(url: try files.file("a.txt"), label: "a"),
        b: SessionFile(url: try files.file("b.txt"), label: "b"), mode: .windowDefault)
    }
    let error = SessionLoadingError.unreadableFile(missing)
    #expect(error.errorDescription == "Seamerge can’t read “missing.txt”.")
    #expect(error.recoverySuggestion?.isEmpty == false)
  }

  /// A patch that the cache cannot read is named as such; one that it cannot write says that the
  /// comparison failed, as before the cache had errors of its own.
  @Test func patchThatTheCacheCannotKeepIsReportedAsTheWindowsSay() {
    #expect(SessionLoadingError(PatchCacheError.unreadablePatch) == .unreadablePatch)
    let full = SessionLoadingError(PatchCacheError.writingFailed(reason: "The disk is full."))
    #expect(full == .comparisonFailed)
    #expect(full.errorDescription == "Seamerge couldn’t compare the files.")
  }
}
