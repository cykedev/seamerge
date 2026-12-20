import AppKit
import MergeModel
import PaneKit

/// Use Selected Lines: the lines selected in a pane of A, the base or B go into their blocks, or,
/// once every one of them is taken, out again.
extension SessionWindowController {
  /// Takes the lines selected in a pane of an input into their blocks, or takes them out if
  /// every one is taken: in the pane of the context menu that sends it, or else in the pane of
  /// an input with the focus, or that had it last.
  ///
  /// The selection stays where it is, also on an open conflict that the lines resolve: taking
  /// lines is mostly the first of two steps, such as taking lines of the other side as well.
  @objc func useSelectedLines(_ sender: Any?) {
    let pane = (sender as? NSMenuItem)?.representedObject as? PaneView
    // The context menu offers the command only where it has an effect, for the pane it opened on.
    guard imageMerge == nil, pane != nil || canPerform(.useSelectedLines),
      let selected = selectedLines(in: pane), selected.hasEffect,
      let document = presentation.result?.document
    else { return }
    let command = SessionCommand.useSelectedLines
    let name = selected.removes ? command.alternateTitle ?? command.title : command.title
    let before = selected.takenLineCount(in: document)
    resultUndo.carryOut(
      selected.removes
        ? document.planRemovingLines(selected.lines, of: selected.role)
        : document.planUsingLines(selected.lines, of: selected.role),
      named: name)
    guard let after = presentation.result?.document else { return }
    let count = abs(selected.takenLineCount(in: after) - before)
    presentation.announceOutcome(
      selected.removes
        ? String(
          localized: "Removed \(count) lines of \(selected.role.letter)", bundle: .module,
          comment: "VoiceOver after Remove Selected Lines, such as Removed 2 lines of B.")
        : String(
          localized: "Used \(count) lines of \(selected.role.letter)", bundle: .module,
          comment: "VoiceOver after Use Selected Lines, such as Used 2 lines of B."))
  }

  /// Lets the gutter mark the selected lines only in the pane whose selection Use Selected Lines
  /// takes now, as the focus decides it, so that a selection in another pane, such as one kept
  /// after its lines were taken, promises nothing the command does not do.
  func markLinesThatUseSelectedLinesTakes() {
    let taking = focusedPane
    for (_, pane) in layout.sourcePanes {
      pane.marksSelectedLines = pane === taking
    }
  }

  /// The lines selected in the pane of an input with the focus, or that had it last, and what
  /// Use Selected Lines does with them; `nil` if no such pane is in view or no line of a changed
  /// block is selected there.
  var selectedLines: SelectedLines? {
    selectedLines(in: nil)
  }

  /// The lines selected in `pane`, or without one, in the pane of an input with the focus or
  /// that had it last, and what Use Selected Lines does with them; `nil` if that pane is no pane
  /// of an input of a merge in view, or if no line of a changed block is selected there.
  ///
  /// It tells what the command does without making its plan, which needs the text of every
  /// block, since AppKit asks before it shows each menu and for each key equivalent.
  func selectedLines(in pane: PaneView?) -> SelectedLines? {
    let candidate = pane ?? focusedPane
    guard let document = presentation.result?.document, candidate.isShown,
      let role = layout.sourcePanes.first(where: { $0.pane === candidate })?.role
    else { return nil }
    let blocks = presentation.changes.blocks
    var selection: [Block: IndexSet] = [:]
    for (index, lines) in candidate.selectedLinesByBlock where blocks.indices.contains(index) {
      let block = blocks[index]
      guard block.kind != .unchanged else { continue }
      let range = block.lines(in: role)
      var inBlock = lines.intersection(IndexSet(integersIn: range))
      inBlock.shift(startingAt: range.lowerBound, by: -range.lowerBound)
      guard !inBlock.isEmpty else { continue }
      selection[block] = inBlock
    }
    guard !selection.isEmpty else { return nil }
    let removes = document.takesAllLines(selection, of: role)
    return SelectedLines(
      role: role, lines: selection, removes: removes,
      hasEffect: removes ? document.canRemoveLines(selection, of: role) : true)
  }
}

/// The lines selected in the pane of an input, by changed block, and what Use Selected Lines
/// does with them.
struct SelectedLines {
  /// The input whose lines are selected.
  let role: Role

  /// The selected lines of each changed block, counted from the first line of ``role`` there.
  let lines: [Block: IndexSet]

  /// Whether every selected line is taken, so that the command takes them out.
  let removes: Bool

  /// Whether the command changes anything; taking out the last lines of a block that is no
  /// conflict does not.
  let hasEffect: Bool

  /// The number of lines of ``role`` that the blocks of the selection take in `document`.
  func takenLineCount(in document: ResultDocument) -> Int {
    lines.keys.reduce(0) { $0 + document.takenLineCount(of: role, in: $1) }
  }
}
