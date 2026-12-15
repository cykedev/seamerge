import Foundation
import MergeModel

/// A comparison that the window showed, with all that undo and redo bring back of it.
struct ShownComparison {
  /// The comparison of the files, with the result of a merge.
  var shown: ShownSession

  /// Whether the window used the ignore rules of Settings.
  var usesIgnoreRules: Bool

  /// The current block, which the undo or redo of a copy brings back.
  var currentBlock: Int?

  /// Where the window stood between blocks while none was current, which the undo or redo of a
  /// copy brings back.
  var blockAfterPlace: Int?

  /// The runs of unchanged rows as they were collapsed, which the undo or redo of a copy brings
  /// back, or `nil` to collapse them as a new window does.
  var collapsed: CollapsedRows?
}

/// A step of undo or redo that takes back a copy of changes or carries it out again.
struct CopyReturn: Sendable {
  /// The side the text was copied from, which keeps its lines either way.
  var source: Role

  /// The name of the side the text was copied to, as the announcement of the copy says it.
  var targetName: String

  /// Whether the step carries out the copy again rather than taking it back.
  var copiesAgain: Bool

  /// The step that does the opposite.
  var reversed: CopyReturn {
    CopyReturn(source: source, targetName: targetName, copiesAgain: !copiesAgain)
  }
}

/// Compares the files of a session window anew, one comparison at a time, and brings back an
/// earlier comparison as a step of undo or redo.
///
/// Every way to compare anew runs as the one comparison under way: a switch of the comparison
/// mode or the ignore rules as soon as its task runs, and a return of undo or redo at once. Once
/// it takes a moment, the delegate says so. The switcher decides nothing about what to compare;
/// the window does, and shows the outcome.
///
/// The comparison shown before the one in view keeps the texts of its panes, so that undo
/// brings it back at once; the one shown before that lets go of them, unless it is shown again.
/// Every switch would keep a copy of the files otherwise, for as long as the window stays open.
/// Likewise only the step registered last keeps its comparison whole (see ``KeptComparison``).
@MainActor
final class ComparisonSwitcher {
  /// Shows a comparison brought back and what the comparison under way changes.
  weak var delegate: (any ComparisonSwitcherDelegate)?

  /// Whether the files are being compared anew.
  private(set) var isComparing = false

  /// The return to an earlier comparison that undo or redo brings back, while the window makes
  /// it ready away from the main actor; until it shows, the window takes no edit, no command
  /// of the lines and no undo or redo.
  ///
  /// Once the window shows another file or closes, the return is cancelled but stays until its
  /// task ends.
  private(set) var bringingBack: Task<Void, Never>?

  /// The copy of changes that began last, which compares the files anew once it runs, while it
  /// waits to run or runs; it ends once the window shows its outcome.
  private(set) var copying: Task<Void, Never>?

  /// The number of copies begun so far, which tells whether one that ends is the last.
  private var copyCount = 0

  /// The comparison the window showed before the one it shows now.
  private var shownBefore: Session?

  /// The comparison of the step registered last, while the step is on a stack of the undo
  /// manager.
  private weak var newestReturn: KeptComparison?

  /// The task that says that the comparison under way takes a moment, once it has.
  private var progress: Task<Void, Never>?

  private let undoManager: UndoManager
  private let presentation: SessionPresentation
  private let resultUndo: ResultUndo

  /// The key of the user info by which the undo manager marks a group that brings back an
  /// earlier comparison.
  static let bringsBackComparison = UndoManager.UserInfoKey("bringsBackComparison")

  /// How long a comparison runs before the delegate says that it is under way.
  static let progressDelay: Duration = .milliseconds(150)

  /// Creates the switcher of a window whose steps of undo go to `undoManager`, which shows
  /// its comparisons in `presentation`, and whose runs of typing `resultUndo` ends.
  init(undoManager: UndoManager, presentation: SessionPresentation, resultUndo: ResultUndo) {
    self.undoManager = undoManager
    self.presentation = presentation
    self.resultUndo = resultUndo
  }

  /// Begins `copy`, a copy of changes, which runs once the main actor is free and compares the
  /// files anew through ``whileComparingAnew(_:)``; ``copying`` holds it until it ends.
  func beginCopy(_ copy: @escaping @MainActor () async -> Void) {
    copyCount += 1
    let number = copyCount
    copying = Task { [weak self] in
      await copy()
      if let self, copyCount == number {
        copying = nil
      }
    }
  }

  /// Carries out `body`, which compares the files anew, as the one comparison under way.
  ///
  /// - Precondition: No other comparison is under way.
  func whileComparingAnew(_ body: () async -> Void) async {
    beginComparing()
    await body()
    endComparing()
  }

  /// Makes the comparison that begins now the one under way, which the delegate says once it
  /// takes a moment.
  ///
  /// - Precondition: No other comparison is under way.
  private func beginComparing() {
    precondition(!isComparing, "One comparison runs at a time")
    isComparing = true
    delegate?.comparisonSwitcherDidBegin(self)
    progress = Task { [weak self] in
      do {
        try await Task.sleep(for: Self.progressDelay)
      } catch {
        // The comparison ended before it took a moment.
        return
      }
      // It may also have ended while the task waited for the main actor.
      guard !Task.isCancelled, let self else { return }
      delegate?.comparisonSwitcherTakesAMoment(self)
    }
  }

  /// Ends the comparison under way.
  private func endComparing() {
    progress?.cancel()
    progress = nil
    isComparing = false
    delegate?.comparisonSwitcherDidEnd(self)
  }

  /// Notes that the window shows `session` in place of `previous`: `previous` keeps the texts
  /// of its panes, and the comparison shown before it lets go of them unless `session` shares
  /// them.
  func keepShownBefore(_ previous: Session, showing session: Session) {
    if let older = shownBefore, !older.rowLayout.sharesDisplayTexts(with: session.rowLayout) {
      older.rowLayout.letGoOfDisplayTexts()
    }
    shownBefore = previous
  }

  /// Forgets the comparison shown before, as the window shows another file, whose steps of undo
  /// start anew.
  func forgetShownBefore() {
    shownBefore = nil
  }

  /// Registers the step that shows `comparison` again, named `name`: on the undo stack, or on
  /// the redo stack while undoing; for a step that takes back a copy or carries it out again,
  /// `copy` tells which.
  func registerReturn(
    to comparison: ShownComparison, named name: String, copy: CopyReturn? = nil
  ) {
    let kept = KeptComparison(comparison)
    newestReturn?.reduce()
    newestReturn = kept
    undoManager.registerUndo(withTarget: self) { switcher in
      switcher.bringBack(kept, named: name, copy: copy)
    }
    undoManager.setActionName(name)
    // The mark stays with the group of the step, whatever names a later step in it gives it.
    undoManager.setActionUserInfoValue(true, forKey: Self.bringsBackComparison)
  }

  /// Shows `comparison` again, as undo or redo of a switch, a reload or a copy: registers the
  /// step that comes back to what the window shows now at once, as the undo manager asks, and
  /// becomes the comparison under way at once, then makes the panes ready away from the main
  /// actor and has the delegate show them.
  ///
  /// Until then the window takes no edit and no command of the lines, nor another undo or redo:
  /// each would change what the step registered for this comparison, which it brings back as it
  /// was. Once the window shows another file or closes meanwhile, it shows nothing.
  ///
  /// The return of a copy brings back the runs collapsed as they were as well. A comparison
  /// that the step kept reduced is compared anew first; should that fail, the window keeps what
  /// it shows, and the delegate says why.
  ///
  /// - Precondition: No other comparison is under way.
  private func bringBack(_ kept: KeptComparison, named name: String, copy: CopyReturn?) {
    guard let delegate else { return }
    // Taken before the step that comes back here reduces it.
    let content = kept.content
    resultUndo.endTypingRun()
    registerReturn(to: delegate.shownComparison(for: self), named: name, copy: copy?.reversed)
    presentation.acceptsEdits = false
    beginComparing()
    bringingBack = Task {
      await bringBack(content, copy: copy)
      bringingBack = nil
      presentation.acceptsEdits = true
      endComparing()
    }
    delegate.comparisonSwitcherDidBeginBringingBack(self)
  }

  /// Makes the panes of `content` ready away from the main actor and has the delegate show
  /// them, unless the task is cancelled meanwhile.
  private func bringBack(_ content: KeptComparison.Content, copy: CopyReturn?) async {
    let comparison: ShownComparison
    switch content {
    case .whole(let whole):
      comparison = whole
    case .reduced(let reduced):
      do throws(MergeModelError) {
        comparison = try await reduced.comparison()
      } catch {
        if !Task.isCancelled {
          await delegate?.comparisonSwitcher(self, didFailToBringBack: error)
        }
        return
      }
    }
    var prepared: PreparedSession?
    while prepared == nil, !Task.isCancelled {
      prepared = await presentation.prepare(
        comparison.shown, collapsed: copy == nil ? nil : comparison.collapsed)
    }
    if let prepared, !Task.isCancelled {
      delegate?.comparisonSwitcher(self, bringsBack: comparison, as: prepared, copy: copy)
    }
  }

  /// Stops bringing back an earlier comparison, as the window shows another file or closes.
  func stopBringingBack() {
    bringingBack?.cancel()
  }
}
