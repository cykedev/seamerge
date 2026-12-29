import AppKit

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
    guard let last = cells.last else { return [] }
    let bytes = byteX(cells.lowerBound)..<byteX(last) + byteCellWidth
    let characters = characterX(cells.lowerBound)..<characterX(cells.upperBound)
    return [bytes, characters].map {
      CGRect(
        x: $0.lowerBound, y: rect.minY, width: $0.upperBound - $0.lowerBound, height: rect.height)
    }
  }
}
