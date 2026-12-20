import Foundation

/// A step of the selection of lines in a block: a line further down or further up.
package enum LineSelectionStep: Sendable {
  /// A line further down, as Shift-Down Arrow moves.
  case down
  /// A line further up, as Shift-Up Arrow moves.
  case up
}

/// A selection of whole lines of one block that the keyboard grows and shrinks a line at a time
/// from a fixed end.
///
/// The ends are boundaries between the lines of the block, counted from 0 above its first line
/// to the count of its lines below its last; the lines between anchor and head are selected.
struct BlockLineSelection {
  /// The index of the block among the blocks of the content.
  let block: Int

  /// The generation of the content the selection was made in.
  let contentGeneration: Int

  /// The rows of the block that stand for lines, in order: its lines, by their index.
  let lineRows: [Int]

  /// The boundary that stays.
  let anchor: Int

  /// The boundary that the steps move.
  var head: Int

  /// The range of the text that the selection last set, by which it tells whether the user has
  /// selected something else since.
  var range = NSRange()

  /// The boundary after `step`, or `nil` if it would leave the lines of the block.
  func head(after step: LineSelectionStep) -> Int? {
    let head = head + (step == .down ? 1 : -1)
    return (0...lineRows.count).contains(head) ? head : nil
  }

  /// The lines between the anchor and the head, as indices among the lines of the block.
  var lines: Range<Int> {
    min(anchor, head)..<max(anchor, head)
  }

  /// The line at the head, which the steps bring into view: the last selected line when the
  /// selection grows downward, the first when it grows upward, and the line at the anchor
  /// without lines.
  var headLine: Int {
    head > anchor ? head - 1 : head
  }
}
