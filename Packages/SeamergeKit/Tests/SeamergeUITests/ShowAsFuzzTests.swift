import AppKit
import ByteCompare
import FolderCompareTestSupport
import GitSupport
import MergeModel
import RandomTestSupport
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Random work in a window of two folders whose files show as text and as hex: nothing of the
/// user's is ever lost unasked, and a file that differs from the one on disk counts as unsaved.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct ShowAsFuzzTests {
  /// What another app may write into a file, and what the files hold at first.
  private static let contents: [Data] = {
    let lines = (1...30).map { "line \($0) of the file" }
    let text = lines.joined(separator: "\n") + "\n"
    let other = text.replacing("line 7 ", with: "LINE 7 ").replacing("line 21 ", with: "")
    return [
      Data(text.utf8), Data(other.utf8), Data(other.replacing("\n", with: "\r\n").utf8),
      Data(other.replacing("line 12 ", with: "line\u{0}12 ").utf8), BinaryFiles.database(300),
    ]
  }()

  private enum Step: CaseIterable {
    case show, copy, undo, redo, save, write, switchFile, swap, align

    /// The steps as often as they come, those that change something more often.
    static let weighted = allCases + [.show, .copy, .copy, .undo, .redo]
  }

  @Test(arguments: UInt64(1)...6)
  func nothingIsLostUnsaid(seed: UInt64) async throws {
    var random = SplitMix64(seed: seed)
    let folders = try SampleFolders()
    let names = ["a.txt", "b.txt", "c.txt"]
    for (index, name) in names.enumerated() {
      try Self.contents[0].write(to: folders.left.appending(path: name))
      try Self.contents[index + 1].write(to: folders.right.appending(path: name))
    }
    let prompts = PromptRecorder()
    let collection = FileCollection(
      files: names.enumerated().map { index, name in
        CollectedFile(
          old: SessionFile(url: folders.left.appending(path: name), label: name),
          new: SessionFile(url: folders.right.appending(path: name), label: name),
          difftool: DifftoolContext(
            path: name, leftRole: .before, rightRole: .workingCopy,
            filePosition: FilePosition(number: index + 1, count: names.count)))
      })
    let controller = try await Windows.controller(for: collection, prompts: prompts)
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.fileLoad?.value
    let undoManager = controller.sessionUndoManager
    var history: [String] = []
    var unsavedCount = 0

    for _ in 0..<150 {
      let step = try #require(Step.weighted.randomElement(using: &random))
      history.append("\(step)")
      switch step {
      case .show:
        guard
          let view = FileView.allCases.filter(controller.offeredViews.contains)
            .randomElement(using: &random)
        else { continue }
        controller.perform(view.command)
      case .copy:
        controller.copyToRight(nil)
        await controller.comparisonSwitcher.copying?.value
      case .undo where controller.allowsUndo && undoManager.canUndo: undoManager.undo()
      case .redo where controller.allowsRedo && undoManager.canRedo: undoManager.redo()
      case .undo, .redo: continue
      case .save: _ = await controller.saveChangedFiles()
      case .write:
        let name = controller.shownPath
        prompts.reloadsChangedResult = Bool.random(using: &random)
        try #require(Self.contents.randomElement(using: &random))
          .write(to: folders.right.appending(path: name))
        await controller.diskWatch.reloadChangedFiles()
      case .switchFile:
        controller.showFile(at: Int.random(in: 0..<names.count, using: &random))
        await controller.fileLoad?.value
      case .swap: controller.swapSides(nil)
      case .align:
        controller.perform(
          controller.byteAlignment == .offset ? .alignInsertedBytes : .compareByOffset)
      }
      try await untilAtRest(controller)
      try check(controller, folder: folders.right, names: names, "\(seed): \(history)")
      unsavedCount += controller.hasUnsavedChanges ? 1 : 0
    }
    print("Seed \(seed): \(unsavedCount) steps with unsaved changes")
    #expect(unsavedCount > 5, "The steps copy changes")
  }

  /// Waits until nothing is compared or read, and the bytes in view are those of the lines.
  private func untilAtRest(_ controller: SessionWindowController) async throws {
    try await Polling.until(
      {
        controller.readingAnew == nil && !controller.comparisonSwitcher.isComparing
          && controller.comparisonSwitcher.bringingBack == nil && !controller.waitsForComparison
          && !controller.diskWatch.isReloading && bytesAreThoseOfTheLines(in: controller)
      }, lookingEvery: .milliseconds(2), remaining: "the window to be at rest")
  }

  private func bytesAreThoseOfTheLines(in controller: SessionWindowController) -> Bool {
    guard let hex = controller.phase.hex, hex.sides.holdsLines else { return true }
    let inputs = controller.presentation.changes.session.inputs
    return Side.allCases.allSatisfy { hex.sides.byteCount(of: $0) == inputs[$0].bytes.count }
  }

  /// A side of the window that differs from the file on disk counts as unsaved, and closing asks.
  private func check(
    _ controller: SessionWindowController, folder right: URL, names: [String], _ comment: String
  ) throws {
    let navigator = try #require(controller.collectionNavigator)
    var differs = false
    for name in names {
      let held =
        name == controller.shownPath && controller.holdsLines
        ? controller.presentation.changes.session.inputs.b.bytes
        : navigator.changedFiles[name]?.session.inputs.b.bytes
      if let held, held != (try Data(contentsOf: right.appending(path: name))) {
        differs = true
      }
    }
    #expect(controller.hasUnsavedChanges == differs, "\(comment)")
    #expect(controller.window?.isDocumentEdited == differs, "\(comment)")
  }
}
