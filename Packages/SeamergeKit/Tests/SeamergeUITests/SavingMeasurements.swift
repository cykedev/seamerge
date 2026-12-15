import AppKit
import Foundation
import MergeModel
import Testing

@testable import SeamergeUI

/// Measures saving a large file: the result of a merge, and a file of a comparison that took a
/// copied change, each from Save until the file is written, with the longest hold of the main
/// actor meanwhile.
///
/// The measurements run only on demand, never in the check of the repository: the environment
/// variable `SEAMERGE_MEASURE_SAVING` names the case of ``LargeFileCase``, and
/// `SEAMERGE_MEASURE_OUTPUT` the file the values go into, as for ``LargeFileMeasurements``.
/// `Scripts/measure-large-files.sh` runs them in a release build. The two files of a comparison
/// are merged without a base, so that each of their changes is a conflict, as in
/// ``MergeWorkMeasurements``; a merge has no file of a comparison to save.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(10)))
struct SavingMeasurements {
  /// The case the environment chooses, if any.
  nonisolated static var chosenCase: String? {
    ProcessInfo.processInfo.environment["SEAMERGE_MEASURE_SAVING"]
  }

  /// Whether the chosen case is a comparison, whose files can take a copied change.
  nonisolated static var choosesAComparison: Bool {
    LargeFileCase.all.first { $0.name == chosenCase }?.isMerge == false
  }

  /// How often each save is measured; the median counts, and the most beside it.
  static let runs = 7

  /// Saves the result of a merge of the files of the chosen case, which takes B into a conflict
  /// and loses it again by undo in turn, and records how long saving takes, `save-result`, and
  /// the longest hold of the main actor meanwhile, `save-result-longest-hold`.
  @Test(.enabled(if: chosenCase != nil))
  func measureSavingTheResultOfTheChosenCase() async throws {
    let largeCase = try Self.largeCase()
    let recorder = try LargeFileRecorder(caseName: largeCase.name)
    let folder = Self.newFolder()
    defer { Self.remove(folder) }
    let files = try LargeFileRun.writeFiles(of: largeCase, into: folder)
    let label = "file.\(largeCase.fileExtension)"
    let session = try await Session.merge(
      base: try files.base.map { try SourceFile(contentsOf: $0, label: label) },
      a: try SourceFile(contentsOf: files.a, label: label),
      b: try SourceFile(contentsOf: files.b, label: label))
    let resultURL = folder.appending(path: "result.\(largeCase.fileExtension)")
    let prompts = PromptRecorder()
    prompts.openConflictsChoice = .saveWithMarkers
    let controller = try Windows.controller(
      for: session, context: SessionContext(resultURL: resultURL), prompts: prompts)
    defer { controller.close() }
    let presentation = controller.presentation
    let conflict = try #require(
      presentation.changes.blocks.indices.first {
        presentation.changes.blocks[$0].kind == .conflict
      }, "\(largeCase.name) merges into a conflict")

    var timings: [String: [Duration]] = [:]
    for run in 0..<Self.runs {
      // Each save writes the whole result: once with B in the conflict, once as it was before.
      if run.isMultiple(of: 2) {
        presentation.setCurrentBlock(conflict)
        controller.perform(.useB)
      } else {
        controller.sessionUndoManager.undo()
      }
      controller.endEvent()
      try #require(controller.isResultEdited, "Run \(run) has a result to save")
      let measured = try await Self.measureSaving {
        await controller.save()
      }
      timings["save-result", default: []].append(measured.duration)
      timings["save-result-longest-hold", default: []].append(measured.longestHold)
      try #require(!controller.isResultEdited, "Save wrote the result")
    }
    #expect(prompts.questions.allSatisfy { $0.hasPrefix("save with") })
    Self.record(timings, in: recorder)
    let size = try FileManager.default.attributesOfItem(atPath: resultURL.path)[.size] as? Int
    recorder.record("save-result-size", Double(size ?? 0) / 1_048_576, unit: "MB")
    recorder.finish()
  }

  /// Saves the newer file of the chosen case, which takes a copied change and loses it again by
  /// undo in turn, and records how long saving takes, `save-side`, and the longest hold of the
  /// main actor meanwhile, `save-side-longest-hold`.
  @Test(.enabled(if: choosesAComparison))
  func measureSavingASideOfTheChosenCase() async throws {
    let largeCase = try Self.largeCase()
    let recorder = try LargeFileRecorder(caseName: largeCase.name)
    let folder = Self.newFolder()
    defer { Self.remove(folder) }
    let files = try LargeFileRun.writeFiles(of: largeCase, into: folder)
    let label = "file.\(largeCase.fileExtension)"
    let session = try await Session.diff(
      old: try SourceFile(contentsOf: files.a, label: label),
      new: try SourceFile(contentsOf: files.b, label: label), mode: .windowDefault)
    let prompts = PromptRecorder()
    let controller = try Windows.controller(for: session, prompts: prompts)
    defer { controller.close() }
    let presentation = controller.presentation
    presentation.jump(to: presentation.changes.blocks.count / 2)
    try #require(controller.canPerform(.copyToRight), "The newer file can take a copy")

    var timings: [String: [Duration]] = [:]
    for run in 0..<Self.runs {
      // Each save writes the whole file: once with the copy, once as it was before it.
      if run.isMultiple(of: 2) {
        controller.perform(.copyToRight)
        await controller.comparisonSwitcher.copying?.value
      } else {
        controller.sessionUndoManager.undo()
        await controller.comparisonSwitcher.bringingBack?.value
      }
      controller.endEvent()
      try #require(controller.changedSides.hasChangedFiles, "Run \(run) has a file to save")
      let measured = try await Self.measureSaving {
        await controller.saveChangedFiles()
      }
      timings["save-side", default: []].append(measured.duration)
      timings["save-side-longest-hold", default: []].append(measured.longestHold)
      try #require(!controller.changedSides.hasChangedFiles, "Save wrote the newer file")
    }
    #expect(prompts.questions.isEmpty)
    Self.record(timings, in: recorder)
    recorder.finish()
  }

  /// How long a save took and the longest hold of the main actor meanwhile.
  private struct Saving {
    let duration: Duration
    let longestHold: Duration
  }

  /// Carries out `save`, which must tell that it saved, and measures it.
  private static func measureSaving(_ save: () async -> Bool) async throws -> Saving {
    let clock = ContinuousClock()
    let start = clock.now
    var isSaved = false
    var duration = Duration.zero
    let held = await LargeFileRun.longestHold {
      isSaved = await save()
      duration = clock.now - start
    }
    try #require(isSaved, "The window saved")
    return Saving(duration: duration, longestHold: held)
  }

  /// Records the median and the most of each metric of `timings`.
  private static func record(_ timings: [String: [Duration]], in recorder: LargeFileRecorder) {
    for (metric, durations) in timings.sorted(by: { $0.key < $1.key }) {
      let sorted = durations.sorted()
      recorder.record(metric, sorted[sorted.count / 2])
      recorder.record("\(metric)-max", sorted[sorted.count - 1])
    }
  }

  /// The case the environment chooses.
  private static func largeCase() throws -> LargeFileCase {
    let name = try #require(chosenCase)
    return try #require(LargeFileCase.all.first { $0.name == name }, "No case \(name)")
  }

  /// A new folder for the files of a measurement.
  private static func newFolder() -> URL {
    FileManager.default.temporaryDirectory
      .appending(path: "SavingMeasurements-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  private static func remove(_ folder: URL) {
    #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
  }
}
