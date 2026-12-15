import AppKit
import MergeModel
import SessionStorage

/// The work of a merge kept on disk: put back as the window opens, captured after each step, and
/// removed once the merge is finished.
extension SessionWindowController {
  /// Notes a step that changed the work: one of the user, rather than one that puts earlier work
  /// back, ends the note of restored work in the subtitle and has the work captured.
  func workDidChange() {
    guard let workKeeper, workKeeper.workDidChange(), restoredWorkNote.end() else { return }
    sessionDidChange()
  }

  /// The work in the window as values, or `nil` while the window shows no result whose work it
  /// keeps, such as while it waits for its comparison or says why it cannot show it.
  var workSnapshot: WorkSnapshot? {
    guard case .ready = phase, binaryMerge == nil, let workKeeper, let saving,
      let result = presentation.result
    else { return nil }
    return WorkSnapshot(
      document: result.document, text: result.text, format: saving.format,
      currentBlock: presentation.currentBlock.map { presentation.changes.blocks[$0] },
      savedAt: workKeeper.now())
  }

  /// Whether a session that ends with `outcome` finishes the merge: its result saved as the
  /// window shows it, without open conflicts, so that nothing of the work is left to keep.
  func finishesMerge(_ outcome: SessionOutcome) -> Bool {
    guard case .saved = outcome, saving?.url != nil, !isResultEdited,
      let document = presentation.result?.document
    else { return false }
    return document.openConflictCount == 0
  }

  /// Puts back `earlierWork`, which the folder of work held for the merge as the window opened,
  /// and keeps the work under its key from now on.
  ///
  /// The work goes into the result as loaded as a single step of undo, which takes the result
  /// back to how it opened. The block that was current is current again, the subtitle names the
  /// work until the user takes a step, and VoiceOver hears what is back, once the window shows.
  func restore(_ earlierWork: EarlierWork) {
    guard let workKeeper,
      let restored = workKeeper.restore(earlierWork, by: { putBack(earlierWork.work) })
    else { return }
    let (work, restoration) = restored
    if let block = restoration.currentBlock,
      let current = presentation.changes.blocks.firstIndex(of: block)
    {
      presentation.setCurrentBlock(current)
      presentation.showCurrentBlock()
    }
    if let document = presentation.result?.document {
      restoredWorkNote.note(
        RestoredWork(savedAt: work.savedAt, restartedBlockCount: restoration.restartedBlockCount),
        conflictCount: presentation.changes.blocks.count { $0.kind == .conflict },
        openConflictCount: document.openConflictCount)
    }
    sessionDidChange()
    stateDidChange()
  }

  /// Puts `work` into the result as loaded as a single step of undo, and returns it with how it
  /// went back; `nil` if there is none, or nothing of it goes back.
  private func putBack(_ work: MergeWork?) -> (MergeWork, WorkRestoration)? {
    guard let work, let saving, let result = presentation.result,
      let restoration = result.document.planRestoring(work), !restoration.plan.isEmpty
    else { return nil }
    let name = RestoredWork.undoName
    sessionUndoManager.beginUndoGrouping()
    resultUndo.carryOut(restoration.plan, named: name)
    if work.format != saving.format {
      setResultFormat(work.format, named: name)
    }
    sessionUndoManager.endUndoGrouping()
    sessionUndoManager.setActionName(name)
    return (work, restoration)
  }

  /// What the subtitle says about the earlier work the window put back, while it does.
  var restoredWorkSubtitle: String? {
    workKeeper.flatMap {
      restoredWorkNote.subtitle(
        now: $0.now(), calendar: .autoupdatingCurrent, locale: .autoupdatingCurrent)
    }
  }

  /// Tells VoiceOver of the earlier work the window put back, once, if the window shows.
  func announceRestoredWorkOnce() {
    guard window?.isVisible == true, let announcement = restoredWorkNote.takeAnnouncement()
    else { return }
    presentation.announce(announcement)
  }
}
