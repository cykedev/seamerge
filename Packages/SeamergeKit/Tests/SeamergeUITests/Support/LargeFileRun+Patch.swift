import Foundation
import MergeModel
import SessionStorage
import Testing

@testable import SeamergeUI

/// The patch of a case that opens as a patch, as `seamerge patch` or `git diff | seamerge` hands
/// it to the app.
extension LargeFileRun {
  /// The unified diff from the older to the newer file of `largeCase`, as one file of a patch
  /// of Git.
  static func patch(of largeCase: LargeFileCase) throws -> Data {
    let texts = largeCase.texts()
    let side = { (text: String) in
      UnifiedDiff.File.Side.file(SourceFile(bytes: Data(text.utf8), label: "side"))
    }
    return try UnifiedDiff.data(of: [
      UnifiedDiff.File(
        old: side(texts.a), new: side(texts.b),
        names: .path("Sources/Generated.\(largeCase.fileExtension)"))
    ])
  }

  /// Makes the patch of `largeCase` and records its size and its lines, which are to be within
  /// 1 % of those the case names.
  ///
  /// - Returns: What opens the patch as the app opens it: reads it into a cache of copies in
  ///   `folder`, then opens the window of the copy.
  static func preparePatch(
    of largeCase: LargeFileCase, in folder: URL, recorder: LargeFileRecorder
  ) throws -> () async throws -> SessionWindowController {
    let unifiedDiff = try patch(of: largeCase)
    recorder.record("patch-size", Double(unifiedDiff.count) / 1_048_576, unit: "MB")
    let lineCount = unifiedDiff.count { $0 == UInt8(ascii: "\n") }
    recorder.record("patch-lines", Double(lineCount), unit: "lines")
    let expected = try #require(largeCase.patchLineCount, "\(largeCase.name) opens as a patch")
    try #require(
      abs(lineCount - expected) <= expected / 100,
      "The patch of \(largeCase.name) has \(lineCount) lines, not about \(expected)")
    let cache = PatchCache(folder: folder.appending(path: "Patch", directoryHint: .isDirectory))
    return {
      let copy = try await cache.keep(unifiedDiff, fileName: "change.patch")
      return try await SessionWindowController.openPatch(
        copy, undoManager: UndoManager(), settings: .private())
    }
  }
}
