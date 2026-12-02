import MergeModel

/// A comparison that a step of undo or redo brings back, as the step keeps it.
///
/// The step registered last keeps its comparison whole, so that undo or redo brings it back at
/// once. Once another step is registered, the comparison of two files keeps only what it
/// compares, and is compared anew when undo or redo reaches its step, which takes as long as
/// comparing the files did. A step that kept every comparison whole would keep the text and the
/// lines of the file that a copy changed and all that comparing it found, about three times the
/// size of that file, for as long as the window stays open; reduced, it keeps the bytes of that
/// file and shares those of the other one. A merge stays whole, since its result is made of that
/// very comparison.
@MainActor
final class KeptComparison {
  /// How the step keeps the comparison.
  enum Content {
    /// The comparison as the window showed it.
    case whole(ShownComparison)

    /// What the comparison of two files compares, with all else the step brings back.
    case reduced(ReducedComparison)
  }

  /// How the step keeps the comparison now.
  private(set) var content: Content

  /// What the comparison is reduced to, or `nil` for a merge, which stays whole.
  private let reduction: ReducedComparison?

  /// Keeps `comparison` whole, until ``reduce()``.
  init(_ comparison: ShownComparison) {
    content = .whole(comparison)
    reduction = comparison.shown.result == nil ? ReducedComparison(comparison) : nil
  }

  /// Lets go of all of a comparison of two files but what it compares, as another step becomes
  /// the one registered last.
  func reduce() {
    if let reduction {
      content = .reduced(reduction)
    }
  }
}

/// A comparison of two files reduced to what it compares, with all else that undo or redo
/// brings back of it.
struct ReducedComparison {
  /// What the comparison compares.
  let setup: Session.Setup

  /// Whether the window used the ignore rules of Settings.
  let usesIgnoreRules: Bool

  /// The current block.
  let currentBlock: Int?

  /// Where the window stood between blocks while none was current.
  let blockAfterPlace: Int?

  /// Which runs of unchanged rows were collapsed, without the grid they lie in, which holds the
  /// files.
  let expansion: CollapsedRows.Expansion?

  init(_ comparison: ShownComparison) {
    setup = comparison.shown.session.setup
    usesIgnoreRules = comparison.usesIgnoreRules
    currentBlock = comparison.currentBlock
    blockAfterPlace = comparison.blockAfterPlace
    expansion = comparison.collapsed?.expansion
  }

  /// The comparison, its files compared anew away from the main actor.
  ///
  /// - Throws: The error of the comparison.
  @concurrent
  func comparison() async throws(MergeModelError) -> ShownComparison {
    comparison(of: try await setup.session())
  }

  /// The comparison as `session` gives it, the setup compared anew.
  ///
  /// Should the files come out other than the window showed them, as when an ignore rule meets
  /// its time limit only now, the comparison has no current block and no collapsed runs of its
  /// own, which would name blocks and rows of another comparison.
  func comparison(of session: Session) -> ShownComparison {
    guard session.ignoreRuleProblems == setup.ignoreRuleProblems else {
      return ShownComparison(
        shown: .comparison(session), usesIgnoreRules: usesIgnoreRules, currentBlock: nil,
        blockAfterPlace: nil, collapsed: nil)
    }
    return ShownComparison(
      shown: .comparison(session), usesIgnoreRules: usesIgnoreRules, currentBlock: currentBlock,
      blockAfterPlace: blockAfterPlace,
      collapsed: expansion.map { CollapsedRows(session: session, expansion: $0) })
  }
}
