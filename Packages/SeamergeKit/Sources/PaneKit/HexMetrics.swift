import AppKit
import TextBasics

/// Where the offset, the bytes and the characters of a row stand in a hex pane.
struct HexMetrics: Equatable {
  /// The cells after which a wider gap divides a row of 16 bytes in halves.
  private static let cellsBeforeGap = 8

  /// The width of the gutter: the offset and the slot of the marker.
  let gutterWidth: CGFloat

  /// Where the offsets end, on which they line up.
  let offsetEnd: CGFloat

  /// The width of a character of the bytes.
  let characterWidth: CGFloat

  /// The width of a digit of an offset.
  let offsetDigitWidth: CGFloat

  private let bytesPerRow: Int

  /// The metrics of rows of at most `bytesPerRow` bytes with offsets of `offsetDigitCount` digits
  /// in the fonts of `theme`.
  init(theme: Theme, bytesPerRow: Int, offsetDigitCount: Int) {
    self.bytesPerRow = bytesPerRow
    characterWidth = theme.characterWidth
    offsetDigitWidth = theme.offsetDigitWidth
    offsetEnd = Theme.gutterLeadingInset + CGFloat(offsetDigitCount) * offsetDigitWidth
    let width = offsetEnd + Theme.gutterNumberSpacing + Theme.markerSlotWidth
    gutterWidth = (width / Theme.layoutGrid).rounded(.up) * Theme.layoutGrid
  }

  /// The width of the cell of a byte: its two digits, and half a character to its neighbors.
  var byteCellWidth: CGFloat {
    (2.5 * characterWidth).rounded()
  }

  /// The width of the cell of a character, on whole points, so that the fills of neighbors meet.
  var characterCellWidth: CGFloat {
    characterWidth.rounded()
  }

  /// Where the cell of the byte at `index` begins.
  func byteX(_ index: Int) -> CGFloat {
    gutterWidth + Theme.textInset + CGFloat(index) * byteCellWidth
      + (index >= Self.cellsBeforeGap ? characterCellWidth : 0)
  }

  /// Where the cell of the character at `index` begins.
  func characterX(_ index: Int) -> CGFloat {
    byteX(bytesPerRow - 1) + byteCellWidth + Theme.textInset + CGFloat(index) * characterCellWidth
  }

  /// The width of a whole row, up to the end of its last character.
  var rowWidth: CGFloat {
    characterX(bytesPerRow)
  }

  /// What `cells` of the row at `rect` take of it: a part among the bytes, and one among the
  /// characters.
  func parts(of cells: Range<Int>, in rect: CGRect) -> [CGRect] {
    [HexColumn.bytes, .characters].compactMap { part(of: cells, in: $0, of: rect) }
  }

  /// What `cells` of the row at `rect` take of it in `column`, or `nil` for no cells.
  func part(of cells: Range<Int>, in column: HexColumn, of rect: CGRect) -> CGRect? {
    guard let last = cells.last else { return nil }
    let (start, end) =
      switch column {
      case .bytes: (byteX(cells.lowerBound), byteX(last) + byteCellWidth)
      case .characters: (characterX(cells.lowerBound), characterX(cells.upperBound))
      }
    return CGRect(x: start, y: rect.minY, width: end - start, height: rect.height)
  }

  /// The column that `x` lies in, with half of the room between the columns, or `nil` beside both.
  func column(at x: CGFloat) -> HexColumn? {
    let room = Theme.textInset / 2
    if x >= byteX(0) - room, x < characterX(0) - room { return .bytes }
    if x >= characterX(0) - room, x < rowWidth + room { return .characters }
    return nil
  }

  /// The cell of `column` closest to `x`.
  func cell(at x: CGFloat, in column: HexColumn) -> Int {
    let cells = 0..<bytesPerRow
    let next = cells.partitioningIndex { cell in
      switch column {
      case .bytes: byteX(cell) > x
      case .characters: characterX(cell) > x
      }
    }
    return max(next - 1, 0)
  }
}
