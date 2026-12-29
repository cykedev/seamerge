import AppKit
import GitSupport
import MergeModel
import PaneKit
import SessionStorageTestSupport
import Testing

@testable import SeamergeUI
@testable import SessionStorage

/// Files as long as those of everyday work in a window with the settings it starts with, so that
/// it collapses their unchanged lines as it opens: the way to test whatever changes what the
/// panes show.
///
/// The files lie in a temporary folder, where ``write(_:to:)`` changes them as another app does.
/// The window answers every question so that the change goes on.
@MainActor
final class LongFiles {
  /// What the window compares, and who asked for it.
  enum Kind: CaseIterable, CustomTestStringConvertible {
    /// A merge that `git mergetool` waits for.
    case mergetool

    /// The same of a file that both sides added.
    case mergetoolWithoutBase

    /// A file with conflict markers, as `seamerge resolve` opens it.
    case conflictFile

    /// Two files side by side.
    case comparison

    /// The kinds that have a result.
    static let merges = [Kind.mergetool, .mergetoolWithoutBase, .conflictFile]

    var testDescription: String { "\(self)" }
  }

  /// What another app makes of a file of 200 lines.
  enum Rewriting: CaseIterable, CustomTestStringConvertible {
    case empty, oneLine, muchShorter, oneLineLess, asLong, oneLineMore, muchLonger

    var testDescription: String { "\(self)" }

    var text: String {
      switch self {
      case .empty: ""
      case .oneLine: "line 1\n"
      case .muchShorter: LongFiles.text([3: "rewritten"], lineCount: 20)
      case .oneLineLess: LongFiles.text([3: "rewritten"], lineCount: 199)
      case .asLong: LongFiles.text([3: "rewritten"])
      case .oneLineMore: LongFiles.text([3: "rewritten"], lineCount: 201)
      case .muchLonger: LongFiles.text([3: "rewritten"], lineCount: 500)
      }
    }
  }

  nonisolated static let base = text()
  nonisolated static let a = text([3: "line 3 from A", 100: "line 100 from A"])
  nonisolated static let b = text([3: "line 3 from B", 150: "line 150 from B"])

  let folder: URL
  let prompts = PromptRecorder()
  let undoManager = UndoManager()
  let controller: SessionWindowController

  /// The file that the merge saves into, or the newer file of a comparison.
  let file: URL

  /// The lines `line 1` to `line 200`, or up to `lineCount`, with `changes` in place of those
  /// with their numbers.
  nonisolated static func text(_ changes: [Int: String] = [:], lineCount: Int = 200) -> String {
    (1...lineCount).map { (changes[$0] ?? "line \($0)") + "\n" }.joined()
  }

  /// ``text(_:lineCount:)`` with a conflict in line 3 and at `lastConflict`.
  nonisolated static func conflictText(lineCount: Int = 200, lastConflict: Int = 150) -> String {
    func conflict(_ line: Int) -> String {
      "<<<<<<< HEAD\nline \(line) from B\n=======\nline \(line) from A\n>>>>>>> feature"
    }
    return text([3: conflict(3), lastConflict: conflict(lastConflict)], lineCount: lineCount)
  }

  /// Opens the window of `kind`, which keeps its work in `work`, if given, and waits with
  /// `pauseBetweenLooks` for changed files to be at rest.
  init(
    _ kind: Kind, work: WorkFolder? = nil, pauseBetweenLooks: @escaping DiskWatch.Pause = {}
  ) async throws {
    folder = FileManager.default.temporaryDirectory.appending(
      path: "LongFiles-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, text) in [("base.txt", Self.base), ("a.txt", Self.a), ("b.txt", Self.b)] {
      try Data(text.utf8).write(to: folder.appending(path: name))
    }
    let folder = folder
    let source = { (name: String) in
      SessionFile(url: folder.appending(path: name), label: name)
    }
    let session: Session
    var context = SessionContext()
    switch kind {
    case .mergetool, .mergetoolWithoutBase:
      file = folder.appending(path: "result.txt")
      try Data(Self.conflictText().utf8).write(to: file)
      session = try await Session.loadMerge(
        base: kind == .mergetool ? source("base.txt") : nil, a: source("a.txt"),
        b: source("b.txt"), mode: .windowDefault)
      context = SessionContext(resultURL: file, waitingCaller: .git)
    case .conflictFile:
      file = folder.appending(path: "story.txt")
      try Data(Self.conflictText().utf8).write(to: file)
      let sides = try await ConflictFile.read(file)
      let side = { [file] (bytes: Data) in
        SessionFile(url: file, label: "story.txt", contents: bytes)
      }
      session = try await Session.loadMerge(
        base: sides.base.map(side), a: side(sides.a), b: side(sides.b), mode: .windowDefault)
      context = SessionContext(resultURL: file, waitingCaller: .commandLine, conflictFile: file)
    case .comparison:
      file = folder.appending(path: "b.txt")
      session = try await Session.diff(
        old: SourceFile(contentsOf: folder.appending(path: "a.txt"), label: "a.txt"),
        new: SourceFile(contentsOf: file, label: "b.txt"), mode: .windowDefault)
    }
    prompts.reloadsChangedResult = true
    prompts.reloadsAnyway = true
    prompts.switchesAnyway = true
    prompts.resetsAnyway = true
    controller = try Windows.controller(
      for: session, content: .lines(keepingWorkIn: work?.keeper()), context: context,
      prompts: prompts, undoManager: undoManager, pauseBetweenLooks: pauseBetweenLooks)
    try #require(
      controller.presentation.allPanes.allSatisfy { pane in
        pane === controller.layout.columnPane || !pane.collapsedRuns.isEmpty
      })
  }

  isolated deinit {
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      Issue.record("Could not remove \(folder.path): \(error)")
    }
  }

  /// Has another app write `text` to `url`, or to ``file``, and the window reload it.
  func write(_ text: String, to url: URL? = nil) async throws {
    try Data(text.utf8).write(to: url ?? file, options: .atomic)
    await controller.diskWatch.reloadChangedFiles()
    controller.endEvent()
  }

  /// Carries out `command` as the menu does and waits until a comparison it starts is over.
  func perform(_ command: SessionCommand) async {
    controller.perform(command)
    await controller.comparisonSwitcher.copying?.value
    controller.endEvent()
  }

  func undo() async {
    undoManager.undo()
    await controller.comparisonSwitcher.bringingBack?.value
    controller.endEvent()
  }

  func redo() async {
    undoManager.redo()
    await controller.comparisonSwitcher.bringingBack?.value
    controller.endEvent()
  }

  /// The number of the first line of the result with `text`, counted from 0.
  func resultRow(of text: String) throws -> Int {
    let lines = try controller.mergeResult.content.text.split(
      separator: "\n", omittingEmptySubsequences: false)
    return try #require(lines.firstIndex { $0 == text })
  }

  /// Records an issue unless the panes in view show what the model says, from the first line to
  /// the last, and hide the same lines behind their bars, none of which was worked on;
  /// the overview bar beside connected sides measures with the same bars.
  func check(
    _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let presentation = controller.presentation
    let panes = presentation.allPanes.filter(\.isShown)
    for pane in panes {
      controller.window?.contentView?.layoutSubtreeIfNeeded()
      let end = pane.documentView.frame.height
      for y in [end, 0] {
        pane.documentView.scroll(CGPoint(x: 0, y: y))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
      }
    }
    let hidden = panes.map { pane in
      pane.collapsedRuns.map { run in
        (pane.documentView.string as NSString).substring(with: pane.textRange(ofRows: run.rows))
      }
    }
    #expect(
      hidden.allSatisfy { $0 == hidden.first }, comment, sourceLocation: sourceLocation)
    #expect(
      hidden.first?.count == presentation.collapsed.runs.count, comment,
      sourceLocation: sourceLocation)
    if let grid = controller.layout.sourcePanes.last?.pane.overviewGrid {
      #expect(
        grid.collapsedRuns.map(\.rows) == presentation.collapsed.runs.map(\.rows), comment,
        sourceLocation: sourceLocation)
    }
    guard let result = presentation.result else { return }
    try controller.checkResultIsShownAsModelled(comment, sourceLocation: sourceLocation)
    for run in presentation.collapsed.runs {
      let state = result.document.segment(for: run.block).state
      #expect([.untouched, .auto].contains(state), comment, sourceLocation: sourceLocation)
    }
  }
}
