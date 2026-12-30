/// A row of the bytes of one side as a hex pane draws it.
///
/// A row without cells has at most a tint, as the rows of a missing file do.
package struct HexRow: Sendable, Hashable {
  /// What stands in a cell of a row.
  package enum Cell: Sendable, Hashable {
    /// A byte of the file, `isHighlighted` where it differs from the one that it faces.
    case byte(UInt8, isHighlighted: Bool)

    /// No byte, where the change that the row belongs to has fewer on this side than on the other.
    case missing
  }

  /// The change that a row belongs to.
  package struct Change: Sendable, Hashable {
    /// The mark in the gutter, at the first row of the change with bytes of this side.
    package var marker: Marker?

    /// The tint of the row.
    package var style: BlockStyle

    /// Whether the change is the current one.
    package var isCurrent: Bool

    /// Creates the change of a row.
    package init(marker: Marker?, style: BlockStyle, isCurrent: Bool) {
      self.marker = marker
      self.style = style
      self.isCurrent = isCurrent
    }
  }

  /// The cells of a row that the selection takes in.
  package struct Selection: Sendable, Hashable {
    /// The cells, those without a byte included.
    package var cells: Range<Int>

    /// The column that the user selected in, or `nil` where the row only shows the place that is
    /// selected on the other side.
    package var column: HexColumn?

    /// The selection of `cells` in `column`.
    package init(cells: Range<Int>, column: HexColumn?) {
      self.cells = cells
      self.column = column
    }
  }

  /// The offset of the first byte, or `nil` for a row without one.
  package var offset: Int?

  /// The cells from the first to the last; fewer than others where the row is short.
  package var cells: [Cell]

  /// The change that the row belongs to, or `nil` for one that is the same on both sides.
  package var change: Change?

  /// The cells that the selection takes in, or `nil` for none.
  package var selection: Selection?

  /// Creates a row.
  package init(
    offset: Int? = nil, cells: [Cell] = [], change: Change? = nil, selection: Selection? = nil
  ) {
    self.offset = offset
    self.cells = cells
    self.change = change
    self.selection = selection
  }

  /// Whether the row belongs to a change that has none of its bytes on this side.
  var lacksItsBytes: Bool {
    change != nil && offset == nil
  }
}
