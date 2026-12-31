import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import RandomTestSupport
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Random work in a window of several files, one step after another without waiting for the window:
/// what it shows belongs to the file it names, the dots are at the changed files, no copy is lost
/// unsaid, no version of another app is written over unasked, and what was saved stays saved.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct CollectionFuzzTests {
  private enum Step: CaseIterable {
    case copy, copyAll, undo, redo, switchMode, reload, write, goTo, goOn, goBack, save

    /// The steps as often as they come, those that change or leave a file more often.
    static let weighted =
      allCases + [.copy, .copy, .copy, .undo, .undo, .write, .write, .goTo, .goOn, .goOn, .goBack]
  }

  @Test(arguments: UInt64(1)...10)
  func nothingIsLostOrMovedToAnotherFile(seed: UInt64) async throws {
    let work = try await RandomWork(seed: seed)
    for _ in 0..<100 {
      for _ in 0..<Int.random(in: 1...5, using: &work.random) {
        let step = try #require(Step.weighted.randomElement(using: &work.random))
        try carryOut(step, in: work)
        for _ in 0..<Int.random(in: 0...3, using: &work.random) {
          await Self.turnOfTheRunLoop()
        }
      }
      try await work.controller.untilAtRest()
      // The window need not have heard yet of what another app wrote.
      await work.controller.diskWatch.reloadChangedFiles()
      try await work.controller.untilAtRest()
      try work.check()
      if Int.random(in: 0..<6, using: &work.random) == 0 {
        try await saveTwice(work)
      }
    }
    #expect(work.workCount > 10 && work.leavingCount > 5, "The steps change and leave files")
    print("Seed \(seed): \(work.workCount) changes, \(work.leavingCount) files left under way")
    try await close(work)
  }

  /// Lets the main run loop turn once, which ends the group of undo of what happened before.
  private static func turnOfTheRunLoop() async {
    await withCheckedContinuation { continuation in
      RunLoop.main.perform { continuation.resume() }
    }
  }

  private func carryOut(_ step: Step, in work: RandomWork) throws {
    let controller = work.controller
    let undoManager = controller.sessionUndoManager
    // Where the window is, and whether its comparison changes, as the step begins.
    work.history.append(
      "\(step)@\(controller.shownPath.prefix(1))\(controller.isChangingComparison ? "~" : "")")
    work.noteWhatIsSeen()
    let isUnderWay = controller.isChangingComparison
    switch step {
    case .copy, .copyAll:
      let command: SessionCommand = step == .copy ? .copyToRight : .copyAllChangesToRight
      if controller.canPerform(command) {
        work.willChangeFileInView(copyingAll: step == .copyAll)
      }
      controller.copy(command, block: controller.presentation.currentBlock)
    case .undo:
      guard controller.allowsUndo, undoManager.canUndo else { return }
      work.willChangeFileInView(copyingAll: false)
      undoManager.undo()
    case .redo:
      guard controller.allowsRedo, undoManager.canRedo else { return }
      work.willChangeFileInView(copyingAll: false)
      undoManager.redo()
    case .switchMode:
      // The menu offers no mode while the window waits for the lines.
      guard controller.canPerform(.compareExactly) else { return }
      if controller.comparisonOptions.mode == .exact {
        controller.ignoreAllWhitespace(nil)
      } else {
        controller.compareExactly(nil)
      }
    case .reload:
      Task { await controller.diskWatch.reloadChangedFiles() }
    case .write:
      // Between the last look at a file and writing it, nothing can tell of another app.
      guard controller.saves.state == .idle else { return }
      try work.writeAsAnotherApp()
    case .goTo:
      controller.showFile(at: Int.random(in: 0..<RandomWork.names.count, using: &work.random))
      work.leavingCount += isUnderWay ? 1 : 0
    case .goOn:
      controller.showNextFile(nil)
      work.leavingCount += isUnderWay ? 1 : 0
    case .goBack:
      controller.showPreviousFile(nil)
      work.leavingCount += isUnderWay ? 1 : 0
    case .save:
      controller.saveChanges(nil)
    }
  }

  /// Saves at rest, over every version of another app, and once more: each file then holds what the
  /// window held of it, and goes on holding it.
  private func saveTwice(_ work: RandomWork) async throws {
    work.history.append("[save twice]")
    work.reloadsChangedFiles = false
    defer { work.reloadsChangedFiles = nil }
    for _ in 1...2 {
      #expect(await work.controller.saveChangedFiles(), work.comment)
      for name in RandomWork.names {
        #expect(try work.right(name) == work.expected(name), "\(name): \(work.comment)")
      }
    }
    try work.check()
    #expect(!work.controller.hasUnsavedChanges, work.comment)
  }

  /// Closes the window with a copy under way: Save writes every change, Don't Save none.
  private func close(_ work: RandomWork) async throws {
    let controller = work.controller
    let saves = Bool.random(using: &work.random)
    work.prompts.unsavedChangesChoice = saves ? .save : .discard
    if controller.canPerform(.copyAllChangesToRight) {
      work.willChangeFileInView(copyingAll: true)
    }
    controller.copyAllChangesToRight(nil)
    controller.showNextFile(nil)
    let before = try RandomWork.names.map(work.right)
    // A version that the user keeps is asked about, and then written over.
    work.reloadsChangedFiles = false
    #expect(await controller.closeAskingFirst(), "\(work.comment)")
    for (name, bytes) in zip(RandomWork.names, before) {
      let expected = saves ? work.expected(name) : bytes
      #expect(try work.right(name) == expected, "\(name), saves \(saves), \(work.comment)")
    }
  }
}

/// A window of three files, and what random work in it should have come to.
@MainActor
private final class RandomWork {
  static let names = ["a.txt", "b.txt", "c.txt"]

  let controller: SessionWindowController
  let prompts = PromptRecorder()
  var random: SplitMix64
  var history: [String] = []
  /// How often a step copied changes, took them back or copied them again.
  var workCount = 0

  /// How often another file was chosen while the comparison in view changed.
  var leavingCount = 0

  /// Whether to reload a file that another app changed, or `nil` to choose at random.
  var reloadsChangedFiles: Bool?

  private let folders: SampleFolders
  private var writeCount = 0

  /// The text of the right side of each file, as the window holds it or else as it is on disk,
  /// when the window was at rest last.
  private var texts: [String: Data] = [:]

  /// What the right side of each file held on disk then.
  private var savedTexts: [String: Data] = [:]

  /// The files that a step since then may have changed.
  private var changedNames: Set<String> = []

  /// The files whose changes were all copied since then, with nothing to take that back.
  private var copiedNames: Set<String> = []

  /// What another app wrote into a file last, until the user has seen it or was asked about it.
  private var unseen: [String: Data] = [:]

  init(seed: UInt64) async throws {
    random = SplitMix64(seed: seed)
    folders = try SampleFolders()
    for name in Self.names {
      try Self.text(of: name, changing: "old").write(to: folders.left.appending(path: name))
      try Self.text(of: name, changing: "new").write(to: folders.right.appending(path: name))
    }
    let (left, right) = (folders.left, folders.right)
    let collection = FileCollection(
      files: Self.names.enumerated().map { index, name in
        CollectedFile(
          old: SessionFile(url: left.appending(path: name), label: name),
          new: SessionFile(url: right.appending(path: name), label: name),
          difftool: DifftoolContext(
            path: name, leftRole: .before, rightRole: .workingCopy,
            filePosition: FilePosition(number: index + 1, count: Self.names.count)))
      })
    controller = try await Windows.controller(for: collection, prompts: prompts)
    await controller.fileLoad?.value
    prompts.whileAskingToReloadChangedFile = { [unowned self] in answerWhetherToReload() }
    for name in Self.names {
      texts[name] = try self.right(name)
      savedTexts[name] = texts[name]
    }
  }

  isolated deinit {
    controller.close()
  }

  var comment: Comment {
    "\(history.suffix(40).joined(separator: " "))"
  }

  /// The text of a file whose first line names it, and which has a few lines with `word` in them.
  private static func text(of name: String, changing word: String) -> Data {
    let lines = (1...40).map { $0 % 10 == 5 ? "line \($0) \(word)" : "line \($0)" }
    return Data((["file \(name)"] + lines).joined(separator: "\n").utf8) + Data("\n".utf8)
  }

  func right(_ name: String) throws -> Data {
    try Data(contentsOf: folders.right.appending(path: name))
  }

  func expected(_ name: String) -> Data? {
    copiedNames.contains(name) ? Self.text(of: name, changing: "old") : texts[name]
  }

  /// Notes that a step is about to change the file whose lines the window shows.
  func willChangeFileInView(copyingAll: Bool) {
    let name = controller.shownPath
    changedNames.insert(name)
    copiedNames.remove(name)
    if copyingAll {
      copiedNames.insert(name)
    }
    workCount += 1
  }

  func writeAsAnotherApp() throws {
    let name = try #require(Self.names.randomElement(using: &random))
    writeCount += 1
    let text = Self.text(of: name, changing: "foreign \(writeCount)")
    // Written at once: a reading that finds the file half written shows it so, and undo of the
    // reload that follows brings that back.
    try text.write(to: folders.right.appending(path: name), options: .atomic)
    changedNames.insert(name)
    copiedNames.remove(name)
    unseen[name] = text
    history.append("[\(writeCount) into \(name)]")
    Task { [controller] in await controller.diskWatch.reloadChangedFiles() }
  }

  private func answerWhetherToReload() {
    prompts.reloadsChangedResult = reloadsChangedFiles ?? Bool.random(using: &random)
    guard let name = Self.names.first(where: { prompts.questions.last?.contains($0) == true })
    else { return }
    history.append(prompts.reloadsChangedResult ? "[reload \(name)]" : "[keep \(name)]")
    unseen[name] = nil
    if prompts.reloadsChangedResult {
      changedNames.insert(name)
      copiedNames.remove(name)
    }
  }

  /// Notes what the window shows now of what another app wrote.
  func noteWhatIsSeen() {
    let shown = controller.presentation.changes.session.inputs.b.bytes
    if unseen[controller.shownPath] == shown {
      unseen[controller.shownPath] = nil
    }
  }

  /// Checks the window at rest, and takes what it holds as what the next steps begin with.
  func check() throws {
    noteWhatIsSeen()
    let navigator = try #require(controller.collectionNavigator)
    let shown = try #require(navigator.shownFile)
    let inputs = controller.presentation.changes.session.inputs
    #expect(controller.shownPath == shown.path, comment)
    #expect(controller.presentation.headers[.b]?.name == shown.path, comment)
    #expect(inputs.a.url == shown.old.url && inputs.b.url == shown.new.url, comment)

    var differing: Set<String> = []
    for name in Self.names {
      let kept = navigator.changedFiles[name]?.session.inputs.b.bytes
      let held = name == shown.path ? inputs.b.bytes : kept
      let onDisk = try right(name)
      let text = held ?? onDisk
      #expect(text.starts(with: Data("file \(name)\n".utf8)), "\(name): \(comment)")
      #expect(name != shown.path || kept == nil, comment)
      if text != onDisk {
        differing.insert(name)
      }
      if copiedNames.contains(name) || !changedNames.contains(name) {
        #expect(text == expected(name), "\(name) lost a change: \(comment)")
      }
      if !changedNames.contains(name), onDisk != savedTexts[name] {
        // Only saving wrote into the file, and only what the window held of it.
        #expect(onDisk == texts[name], "\(name) went back on disk: \(comment)")
      }
      savedTexts[name] = onDisk
      if let foreign = unseen[name] {
        #expect(onDisk == foreign, "\(name) was written over: \(comment)")
      }
      texts[name] = text
    }
    #expect(controller.collectionLayout?.fileList.changedPaths == differing, comment)
    #expect(controller.window?.isDocumentEdited == !differing.isEmpty, comment)
    changedNames = []
    copiedNames = []
    history.append("|")
  }
}
