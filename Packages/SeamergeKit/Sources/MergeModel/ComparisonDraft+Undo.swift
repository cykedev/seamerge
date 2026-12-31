import Foundation
import TextBasics

extension ComparisonDraft {
  /// A step of undo that takes an edit of a draft back, or does it again.
  ///
  /// It holds the text of the lines that changed and nothing of the comparison, so it applies to
  /// any draft whose files have the text the edit left: also to one of a comparison made since, or
  /// of one that undo brought back.
  public struct Step: Sendable {
    /// The side that the edit changed.
    public let side: Side

    /// The changed text, in order, each change referring to the text before and after all of them.
    fileprivate var changes: [ByteReplacement]

    /// The form the file was in, which another comparison of a text that the encoding cannot hold
    /// does not know any more.
    fileprivate(set) var form: DraftText.Form

    /// Where the insertion point stood before the edit, in the text before it, and where it goes
    /// once the step is taken back.
    fileprivate var placeBefore: DraftText.Place

    /// Where the insertion point stood after the edit, and where it goes once the edit is done
    /// again.
    fileprivate var placeAfter: DraftText.Place

    /// The number of bytes of the text that the edit left, which tells a wrong text even from a step
    /// that only brings text back.
    fileprivate var byteCount: Int

    /// The step that takes `change` of the file of `side` back, which moved the insertion point
    /// from `placeBefore` to `placeAfter` and left a text of `byteCount` bytes.
    init(
      _ change: ByteReplacement, on side: Side,
      movingInsertionPointFrom placeBefore: DraftText.Place, to placeAfter: DraftText.Place,
      leaving byteCount: Int, form: DraftText.Form
    ) {
      self.side = side
      self.byteCount = byteCount
      self.form = form
      self.placeBefore = placeBefore
      self.placeAfter = placeAfter
      changes = [change]
    }

    /// Whether the step changes no text, as after typing a character and deleting it again in one
    /// run of typing; it is then no step for the user.
    public var isEmpty: Bool { changes.isEmpty }

    /// The step that takes back this edit and `later`, the one after it, or `nil` if they changed
    /// different sides.
    ///
    /// Typing that goes on joins the step before it, as ``UndoStep/coalesced(with:)`` does in a
    /// merge; the pane decides what goes on. A joined step holds each changed line once, however
    /// often it changed, and none that is again as it was: ``isEmpty`` tells if no text is left.
    public func coalesced(with later: Step) -> Step? {
      guard side == later.side else { return nil }
      var joined = self
      // From the last to the first, so that each leaves the text of those still to come where it
      // was.
      for change in later.changes.reversed() {
        joined.changes.join(change)
      }
      joined.changes.removeAll { $0.old == $0.new }
      joined.placeAfter = later.placeAfter
      joined.byteCount = later.byteCount
      return joined
    }
  }

  /// Takes back the edit of `step`, and puts the insertion point where it stood before the edit;
  /// the step of the result does the edit again, and puts it where the edit left it.
  ///
  /// The rows follow as for any other edit.
  ///
  /// - Precondition: The file has the text that the edit left.
  public mutating func takeBack(_ step: Step) -> Edit {
    let side = step.side
    let byteCount = texts[side].lines.utf8.count
    precondition(byteCount == step.byteCount, "The step belongs to another text")
    var undone = step
    undone.changes = step.changes.map(\.inverse)
    undone.form = texts[side].form
    undone.placeBefore = step.placeAfter
    undone.placeAfter = step.placeBefore
    let changes = carryOut(
      undone.changes, on: side, movingInsertionPointTo: undone.placeAfter, form: step.form)
    undone.byteCount = texts[side].lines.utf8.count
    return Edit(
      changes: changes, insertionPoint: position(of: undone.placeAfter, on: side), step: undone)
  }
}
