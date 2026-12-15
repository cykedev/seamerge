import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

extension LargeFileRun {
  /// One way of copying a change: its direction, and whether the user clicks the button at the
  /// seam or presses the arrow key of block mode.
  private struct CopyGesture {
    let metric: String
    let direction: PaneSeam.CopyDirection
    let byKey: Bool
  }

  /// Copies a change of a comparison to the right and to the left, each with the button at the
  /// seam and with the arrow key of block mode, until the window shows the comparison after the
  /// copy, laid out and drawn, and undoes each copy until the window shows the comparison before
  /// it; with the longest hold of the main actor until the window is laid out.
  ///
  /// The picture stays out of the hold, as in the other phases: it draws every view of the window
  /// anew into a bitmap, which bounds a frame of the screen from above but is not what the main
  /// actor does for it.
  ///
  /// The copies to the right keep the names they had before there were copies to the left,
  /// `copy-click` and `copy-key`, so that earlier measurements compare with them.
  func measureCopying() async throws {
    guard !largeCase.isMerge else { return }
    // A comparison whose files cannot be written would measure nothing, and say nothing of it.
    try #require(
      controller.canPerform(.copyAllChangesToRight) && controller.canPerform(.copyAllChangesToLeft),
      "Both files of \(largeCase.name) can take a copy")
    let gestures = [
      CopyGesture(metric: "copy-click", direction: .toRight, byKey: false),
      CopyGesture(metric: "copy-key", direction: .toRight, byKey: true),
      CopyGesture(metric: "copy-left-click", direction: .toLeft, byKey: false),
      CopyGesture(metric: "copy-left-key", direction: .toLeft, byKey: true),
    ]
    for gesture in gestures {
      try await measureCopying(gesture)
      try await measureUndoingTheCopy(as: gesture.metric)
    }
  }

  /// Copies the change in the middle of the comparison as `gesture` says and records how long
  /// the user waits for the window to show the outcome.
  private func measureCopying(_ gesture: CopyGesture) async throws {
    let presentation = controller.presentation
    let pane = try #require(controller.layout.sourcePane(presentation.arrangement.leadingRole))
    presentation.jump(to: presentation.changes.blocks.count / 2)
    contentView.layoutSubtreeIfNeeded()
    let block = try #require(presentation.currentBlock)
    let seam = try #require(controller.layout.seams.first)
    let button = try #require(
      seam.copyButtons.first { $0.block == block && $0.direction == gesture.direction })
    window.makeFirstResponder(pane.documentView)
    let arrangement = presentation.arrangement
    let target = gesture.direction == .toRight ? arrangement.trailingRole : arrangement.leadingRole
    let textBefore = presentation.changes.session.inputs[target]?.text
    let start = clock.now
    var laidOut = Duration.zero
    let held = try await longestHold {
      if gesture.byKey {
        let key =
          gesture.direction == .toRight ? SessionCommand.rightArrow : SessionCommand.leftArrow
        try press(key, in: controller)
      } else {
        button.performClick(nil)
      }
      await controller.comparisonSwitcher.copying?.value
      contentView.layoutSubtreeIfNeeded()
      laidOut = clock.now - start
    }
    draw()
    let drawn = clock.now - start
    #expect(
      presentation.changes.session.inputs[target]?.text != textBefore,
      "\(gesture.metric) copied a change")
    recorder.record(gesture.metric, laidOut)
    recorder.record("\(gesture.metric)-drawn", drawn)
    recorder.record("\(gesture.metric)-longest-hold", held)
    pause()
  }

  /// Undoes the copy just made and records how long the user waits for the window to show the
  /// comparison before it again, as `metric` followed by `-undo`.
  private func measureUndoingTheCopy(as metric: String) async throws {
    let undoManager = controller.sessionUndoManager
    try #require(undoManager.canUndo, "\(metric) can be undone")
    let start = clock.now
    var laidOut = Duration.zero
    let held = await longestHold {
      undoManager.undo()
      // Undo sets off the comparison it brings back; the window shows it once it is ready.
      await controller.comparisonSwitcher.bringingBack?.value
      contentView.layoutSubtreeIfNeeded()
      laidOut = clock.now - start
    }
    draw()
    recorder.record("\(metric)-undo", laidOut)
    recorder.record("\(metric)-undo-drawn", clock.now - start)
    recorder.record("\(metric)-undo-longest-hold", held)
    pause()
  }
}
