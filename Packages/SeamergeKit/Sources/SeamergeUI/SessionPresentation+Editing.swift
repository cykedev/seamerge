import Foundation
import MergeModel
import PaneKit
import TextBasics
import os

/// Editing the result: typing goes through the plans of the result document, and commands carry
/// out plans in the result pane, so that the text of the pane and the segments of the document
/// never part.
extension SessionPresentation {
  /// Carries out `plan`, a plan of the result document, in the result pane and the document,
  /// shows the outcome, and returns the step that takes it back; `nil` for a comparison, which
  /// has no result to carry it out in.
  ///
  /// With `revealing`, as for undo, redo and a change that did not come from the window, the
  /// result scrolls to what changed, unless some of it is in view: to the first change of the
  /// text, or, where only the decision changed, to its block. A step over several blocks replaces
  /// the text of each, even by the same text, so all of them count. If the plan changed a single
  /// changed block and nothing else, that block becomes the current one, so that the next
  /// decision goes to the block the user sees; otherwise the current block stays.
  ///
  /// - Precondition: `plan` was made for the result as it is.
  func carryOut(_ plan: EditPlan, revealing: Bool = false) -> UndoStep? {
    let before = result?.document
    guard let (step, edits) = carryOutInPane(plan) else { return nil }
    guard revealing, let before else { return step }
    let changed = edits.changedRanges
    if let block = onlyBlock(changedSince: before, at: changed) {
      setCurrentBlock(block)
    }
    if let resultPane = layout.resultPane, resultPane.isShown {
      resultPane.reveal(anyOf: changed.isEmpty ? decisionRanges(changedSince: before) : changed)
    }
    return step
  }

  /// The one changed block that differs from `document`, an earlier result of the same
  /// comparison, in its decision or in its text, which changed at `places` of the result pane;
  /// `nil` if several do, or if text outside every changed block does.
  private func onlyBlock(
    changedSince document: ResultDocument, at places: [Range<Int>]
  ) -> Int? {
    guard let result, let resultPane = layout.resultPane else { return nil }
    // Text outside every changed block counts as `nil`.
    var blocks: Set<Int?> = []
    for (index, block) in result.document.session.blocks.enumerated()
    where result.document.segments[index] != document.segments[index] {
      blocks.insert(changes.index(of: block))
    }
    // Text of the same length in place of typed text leaves its segment as it was. The last
    // character tells the block, as an edit may begin with the line break before it.
    let shownBlocks = resultPane.content.blocks
    for place in places where !place.isEmpty {
      let row = result.row(ofPaneOffset: place.upperBound - 1)
      let index = shownBlocks.partitioningIndex { $0.rows.upperBound > row }
      let isInBlock = index < shownBlocks.count && shownBlocks[index].rows.contains(row)
      blocks.insert(isInBlock ? index : nil)
    }
    return blocks.count == 1 ? blocks.first ?? nil : nil
  }

  /// The text of each changed block in the result pane that the result has decided otherwise
  /// than `document`, an earlier result of the same comparison.
  private func decisionRanges(changedSince document: ResultDocument) -> [Range<Int>] {
    guard let result, let resultPane = layout.resultPane else { return [] }
    return zip(changes.blocks, resultPane.content.blocks).compactMap { block, shown in
      result.document.segment(for: block) == document.segment(for: block)
        ? nil : Range(resultPane.textRange(ofRows: shown.rows))
    }
  }

  /// Carries out `plan` as ``carryOut(_:revealing:)`` does, and returns with the step the edits
  /// of the pane's text.
  private func carryOutInPane(_ plan: EditPlan) -> (step: UndoStep, edits: [PaneEdit])? {
    guard let result, let resultPane = layout.resultPane else { return nil }
    pendingTyping = nil
    var text = result.resultText
    let (edits, replacedTexts) = text.carryOut(plan.replacements)
    var document = result.document
    let step = document.apply(plan, replacedTexts: replacedTexts)
    isCarryingOut = true
    resultPane.carryOut(edits)
    isCarryingOut = false
    show(ResultState(document: document, resultText: text), in: resultPane, after: edits)
    return (step, edits)
  }

  /// Tells VoiceOver `outcome` as ``announceOutcome(_:then:)`` does, with the place of the
  /// current block if it is another one than `previousBlock`, which it was before.
  func announceOutcome(_ outcome: String, comingFrom previousBlock: Int?) {
    announceOutcome(
      outcome,
      then: currentBlock == previousBlock ? nil : currentBlock.flatMap(spokenPlace(ofBlock:)))
  }

  /// Tells VoiceOver `outcome`, what a command or undo did, with the open conflicts that are
  /// left, in the words of the toolbar, and then `place`, where the selection went on to, if it
  /// did.
  func announceOutcome(_ outcome: String, then place: String? = nil) {
    guard let document = result?.document else { return }
    let count = SessionToolbar.countText(
      openConflictCount: document.openConflictCount,
      hasConflicts: changes.blocks.contains { $0.kind == .conflict })
    guard let place else {
      announce(
        String(
          localized: "\(outcome). \(count)", bundle: .module,
          comment: "VoiceOver after a decision, such as Chosen: B. 2 Conflicts Left."))
      return
    }
    announce(
      String(
        localized: "\(outcome). \(count). \(place)", bundle: .module,
        comment:
          "VoiceOver after a decision that went on to the next open conflict, such as Chosen: B. 2 Conflicts Left. Conflict 2 of 3, open, Line 14."
      ))
  }
}

extension SessionPresentation: PaneEditingDelegate {
  /// The edits that carry out an edit of the user in the result, as the document attributes it
  /// to the segments: the edit itself, or edits around the previews in its range; none if it
  /// would only change previews.
  ///
  /// Line breaks of the edit's text become line feeds, as the pane shows every line break.
  func pane(_ pane: PaneView, editsFor edit: PaneEdit) -> [PaneEdit] {
    pendingTyping = nil
    guard pane === layout.resultPane, let result else { return [] }
    let typed = PaneEdit(range: edit.range, text: ResultText.visibleForm(of: edit.text))
    let plan = result.document.plan(for: result.resultText.replacement(for: typed))
    guard !plan.isEmpty else { return [] }
    var text = result.resultText
    let edits = text.carryOut(plan.replacements).edits
    pendingTyping = (plan, edits)
    return edits
  }

  /// Takes over the edits that the pane carried out for the user into the document and shows
  /// the outcome; the delegate learns of the step that takes them back.
  func pane(_ pane: PaneView, didCarryOut edits: [PaneEdit], replacing replacedTexts: [String]) {
    guard let result else { return }
    guard let pending = pendingTyping, pending.edits == edits else {
      // Only edits that the document planned should reach here.
      pendingTyping = nil
      Self.logger.error("The result pane carried out edits that were not planned")
      show(edits.reduce(result) { Self.attributing($1, to: $0) }, in: pane, anew: true)
      delegate?.presentationDidTakeOverUnannouncedChange(self)
      return
    }
    pendingTyping = nil
    var text = result.resultText
    let replaced = text.carryOut(pending.plan.replacements).replacedTexts
    var document = result.document
    let step = document.apply(pending.plan, replacedTexts: replaced)
    show(ResultState(document: document, resultText: text), in: pane, after: edits)
    if let first = edits.first, let last = edits.last {
      delegate?.presentation(
        self, didType: step, at: first.range,
        caret: last.range.lowerBound + last.text.utf16.count)
    }
    // The selection moved while the edit was under way, which followed nothing.
    followInsertionPoint()
  }

  /// Takes over a change of the result pane that nobody announced, as typing would be
  /// attributed, and shows the result anew once the change is over; the undo history ends here,
  /// since the steps before it no longer fit the text.
  ///
  /// The document follows each such change at once, so that a second one before the result is
  /// shown again is attributed to the text the first one left.
  func pane(_ pane: PaneView, didChangeTextWithoutAnnouncing edit: PaneEdit) {
    pendingTyping = nil
    guard let result else { return }
    Self.logger.error(
      "The result changed without an announcement at \(edit.range, privacy: .public)")
    takeOverUnannounced(Self.attributing(edit, to: result), in: pane)
  }

  /// `result` after `edit` of the pane's text, attributed to the segments as typing is.
  private static func attributing(_ edit: PaneEdit, to result: ResultState) -> ResultState {
    let typed = PaneEdit(range: edit.range, text: ResultText.visibleForm(of: edit.text))
    var text = result.resultText
    let plan = result.document.plan(for: text.replacement(for: typed))
    let replaced = text.carryOut(plan.replacements).replacedTexts
    var document = result.document
    document.apply(plan, replacedTexts: replaced)
    return ResultState(document: document, resultText: text)
  }
}
