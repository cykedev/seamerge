/// A copy of the text of changed blocks from one file of a comparison to the other, such as
/// Copy to Right or Copy All Changes to Left.
///
/// The file that takes the text replaces the lines of each block with the lines of the other
/// file, so that both are equal there under the comparison mode.
public struct ChangeCopy: Sendable, Hashable {
  /// Which blocks a copy takes.
  public enum Extent: Sendable, Hashable {
    /// The changed block with this ID.
    case block(Int)

    /// Every changed block, in one run.
    case allChanges
  }

  /// Which blocks the copy takes.
  public let extent: Extent

  /// The file whose text is copied.
  public let source: Side

  /// Copies the text of `block` from the file of `source` to the other file.
  public init(block: Block, from source: Side) {
    extent = .block(block.id)
    self.source = source
  }

  /// Copies the text of every changed block from the file of `source` to the other file.
  public init(allChangesFrom source: Side) {
    extent = .allChanges
    self.source = source
  }

  /// The file that takes the text: the other file of the comparison.
  public var target: Side {
    source.other
  }
}
