import AppKit
import Foundation
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Measures how long a large merge takes to tell which commands it can carry out, as AppKit asks
/// before it shows a menu and the window asks after every step: each command alone, the update
/// of the toolbar, footer and subtitle after a step, and the context menu of a pane; and Copy
/// Block itself, in a pane above the result and in the result.
///
/// The measurements run only on demand, never in the check of the repository: the environment
/// variable `SEAMERGE_MEASURE_COMMANDS` names the case of ``LargeFileCase``, and
/// `SEAMERGE_MEASURE_OUTPUT` the file the values go into, as for ``LargeFileMeasurements``. The
/// two files of a comparison are merged without a base, so that each of their changes is a
/// conflict, and their values go by the name of the case followed by `-merge`, as in
/// ``MergeWorkMeasurements``.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(10)))
struct CommandCheckMeasurements {
  /// The case the environment chooses, if any.
  nonisolated static var chosenCase: String? {
    ProcessInfo.processInfo.environment["SEAMERGE_MEASURE_COMMANDS"]
  }

  /// How often each step is measured; the median counts, and the most beside it.
  static let runs = 11

  /// The commands whose check is recorded by name: the jumps of the Go menu, which look at
  /// every block, and Copy Block, which looks at the text of the current one.
  static let namedCommands: [SessionCommand] = [
    .nextConflict, .previousConflict, .nextChange, .previousChange, .firstChange, .lastChange,
    .copyBlock,
  ]

  /// Records, with the block in the middle current, how long `canPerform` takes for each command
  /// of ``namedCommands``, `check-<command>`, for the slowest command of all,
  /// `check-slowest-command`, and for all of them in turn, `check-every-command`; how long the
  /// window takes to show its state after a step, `state-did-change`; how long the context menu
  /// of B takes to open, `context-menu`; and how long Copy Block takes in B, `copy-block-source`,
  /// and in the result once the block is decided, `copy-block-result`.
  @Test(.enabled(if: chosenCase != nil))
  func measureCheckingTheCommandsOfTheChosenCase() async throws {
    let name = try #require(Self.chosenCase)
    let largeCase = try #require(LargeFileCase.all.first { $0.name == name }, "No case \(name)")
    let recorder = try LargeFileRecorder(
      caseName: MergeWorkMeasurements.recordedName(of: largeCase))
    let texts = largeCase.texts()
    let session = try await Session.merge(
      base: texts.base.map { SourceFile(bytes: Data($0.utf8), label: "base") },
      a: SourceFile(bytes: Data(texts.a.utf8), label: "a"),
      b: SourceFile(bytes: Data(texts.b.utf8), label: "b"))
    let controller = try Windows.controller(for: session)
    defer { controller.close() }
    let window = try #require(controller.window)
    let presentation = controller.presentation
    let b = try #require(controller.layout.sourcePane(.b))
    let result = try controller.mergeResult
    // In the middle, every jump has a block to go to, and none ends its search early.
    let middle = presentation.changes.blocks.count / 2
    presentation.jump(to: middle)
    window.makeFirstResponder(b.documentView)
    window.contentView?.layoutSubtreeIfNeeded()

    var slowest = Duration.zero
    var every = Duration.zero
    for command in SessionCommand.allCases {
      let durations = Self.measure { _ = controller.canPerform(command) }
      if Self.namedCommands.contains(command) {
        Self.record(durations, as: "check-\(command)", in: recorder)
      }
      slowest = max(slowest, Self.median(of: durations))
      every += Self.median(of: durations)
    }
    recorder.record("check-slowest-command", slowest)
    recorder.record("check-every-command", every)
    Self.record(
      Self.measure { controller.stateDidChange() }, as: "state-did-change", in: recorder)
    let event = try Self.secondaryClick(on: b, inBlock: middle)
    Self.record(
      Self.measure { _ = b.documentView.menu(for: event) }, as: "context-menu", in: recorder)
    #expect(presentation.currentBlock == middle, "The menu opened on the current block")

    Self.record(
      Self.measure { controller.copyBlock(nil) }, as: "copy-block-source", in: recorder)
    #expect(controller.pasteboard.string(forType: .string)?.isEmpty == false)
    controller.perform(.useB)
    controller.endEvent()
    // The decision went on to the next conflict, which is open and has no text to copy.
    window.makeFirstResponder(result.documentView)
    presentation.setCurrentBlock(middle)
    controller.pasteboard.clearContents()
    Self.record(
      Self.measure { controller.copyBlock(nil) }, as: "copy-block-result", in: recorder)
    #expect(controller.pasteboard.string(forType: .string)?.isEmpty == false)
    recorder.record("blocks", Double(presentation.changes.blocks.count), unit: "-")
    recorder.finish()
  }

  /// The durations of ``runs`` runs of `body`, sorted.
  private static func measure(_ body: () -> Void) -> [Duration] {
    let clock = ContinuousClock()
    return (0..<runs).map { _ in clock.measure(body) }.sorted()
  }

  private static func median(of sorted: [Duration]) -> Duration {
    sorted[sorted.count / 2]
  }

  /// Records the median of `sorted` as `metric`, and the most as `metric` followed by `-max`.
  private static func record(
    _ sorted: [Duration], as metric: String, in recorder: LargeFileRecorder
  ) {
    recorder.record(metric, median(of: sorted))
    recorder.record("\(metric)-max", sorted[sorted.count - 1])
  }

  /// A secondary click on the first row of `block` of `pane`, which opens its context menu.
  private static func secondaryClick(on pane: PaneView, inBlock block: Int) throws -> NSEvent {
    let textView = pane.documentView
    let window = try #require(textView.window)
    let row = pane.content.blocks[block].rows.lowerBound
    let point = CGPoint(
      x: 20, y: pane.verticalSpan(ofRows: row..<row + 1).lowerBound + pane.theme.rowHeight / 2)
    return try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: textView.convert(point, to: nil), modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1))
  }
}
