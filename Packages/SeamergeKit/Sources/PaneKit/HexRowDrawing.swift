import CoreGraphics

/// What a row of bytes draws and where, worked out before any of it is drawn: the areas that it
/// fills, those that it hatches, and the symbols on its baseline.
struct HexRowDrawing: Equatable {
  /// What an area is filled for, which decides its color.
  enum Fill: Equatable {
    /// The tint of a row that belongs to a change.
    case row

    /// The weaker tint where the change has no bytes on this side.
    case missingBytes

    /// The stronger tint of bytes that differ.
    case changedBytes

    /// The selection in the column that the user selected in.
    case selection

    /// The place of the selection in the other column and on the other side.
    case selectedPlace

    /// The line below bytes that differ, where they must differ without color too.
    case underline

    /// The line at either end of the selection in the column that the user selected in, where that
    /// must differ from the other one without color too.
    case selectionEdge

    /// The cell of the offset at the current change.
    case currentCell

    /// The bar at the edge of a row of any other change.
    case bar
  }

  /// An area with one fill.
  struct Area: Equatable {
    var fill: Fill
    var rect: CGRect
  }

  /// What a symbol stands for.
  enum Symbol: Equatable {
    /// A hexadecimal digit, from 0 to 15.
    case digit(Int)

    /// The character of a byte, or a dot for one that stands for none.
    case character(UInt8)

    /// How a change changed the bytes.
    case mark(Marker)
  }

  /// How a symbol stands out, which decides its font and color.
  enum Style: Hashable {
    case offset
    case mark

    /// A byte that differs, bold.
    case changedByte

    /// Any other byte.
    case byte

    /// A zero, and the dot of a byte that stands for no character.
    case quietByte
  }

  /// A symbol with its left edge.
  struct PlacedSymbol: Equatable {
    var symbol: Symbol
    var style: Style
    var x: CGFloat
  }

  /// The filled areas, in the order in which they lie above each other.
  private(set) var areas: [Area] = []

  /// The areas with fine diagonal lines, where the other side has bytes and this one has none.
  private(set) var hatchedRects: [CGRect] = []

  /// The symbols of the offset, the mark, the bytes and their characters.
  private(set) var symbols: [PlacedSymbol] = []

  /// Works out what `row` draws across `rect` with `metrics`; if it `differsWithoutColor`, with a
  /// line below the bytes that differ and lines at the ends of the selection.
  init(_ row: HexRow, in rect: CGRect, metrics: HexMetrics, differsWithoutColor: Bool) {
    let changed = row.cells.ranges { cell in
      if case .byte(_, isHighlighted: true) = cell { true } else { false }
    }.flatMap { metrics.parts(of: $0, in: rect) }
    if row.change != nil {
      addGround(of: row, in: rect, metrics: metrics)
      areas += changed.map { Area(fill: .changedBytes, rect: $0) }
    }
    if let selection = row.selection {
      areas += [HexColumn.bytes, .characters].compactMap { column in
        metrics.part(of: selection.cells, in: column, of: rect).map {
          Area(fill: column == selection.column ? .selection : .selectedPlace, rect: $0)
        }
      }
    }
    if differsWithoutColor {
      areas += areas.filter { $0.fill == .selection }.map(\.rect).flatMap { selected in
        [selected.minX, selected.maxX - Theme.selectionEdgeWidth].map { x in
          Area(
            fill: .selectionEdge, rect: rect.part(from: x, to: x + Theme.selectionEdgeWidth))
        }
      }
      let height = Theme.changedByteUnderlineHeight
      areas += changed.map { part in
        Area(
          fill: .underline,
          rect: CGRect(x: part.minX, y: part.maxY - height, width: part.width, height: height))
      }
    }
    if let change = row.change {
      addEdge(of: row, change: change, in: rect, metrics: metrics)
    }
    addOffset(of: row, metrics: metrics)
    addBytes(of: row, metrics: metrics)
  }

  private mutating func addGround(of row: HexRow, in rect: CGRect, metrics: HexMetrics) {
    hatchedRects = row.cells.ranges { $0 == .missing }.flatMap { metrics.parts(of: $0, in: rect) }
      .sorted { $0.minX < $1.minX }
    if row.lacksItsBytes {
      areas.append(Area(fill: .missingBytes, rect: rect))
    } else {
      var x = rect.minX
      for missing in hatchedRects {
        areas.append(Area(fill: .row, rect: rect.part(from: x, to: missing.minX)))
        areas.append(Area(fill: .missingBytes, rect: missing))
        x = missing.maxX
      }
      areas.append(Area(fill: .row, rect: rect.part(from: x, to: rect.maxX)))
    }
  }

  /// Marks the edge of a row of `change`: the cell of the offset at the current one, a bar at any
  /// other that has bytes in `row`.
  private mutating func addEdge(
    of row: HexRow, change: HexRow.Change, in rect: CGRect, metrics: HexMetrics
  ) {
    if change.isCurrent {
      areas.append(
        Area(fill: .currentCell, rect: rect.part(from: rect.minX, to: metrics.gutterWidth)))
    } else if !row.lacksItsBytes {
      areas.append(Area(fill: .bar, rect: rect.part(from: rect.minX, to: Theme.blockBarWidth)))
    }
  }

  private mutating func addOffset(of row: HexRow, metrics: HexMetrics) {
    guard let offset = row.offset else { return }
    var digits: [Int] = []
    var rest = offset
    while rest > 0 || digits.count < Theme.minimumOffsetDigits {
      digits.insert(rest & 0xF, at: 0)
      rest >>= 4
    }
    let start = metrics.offsetEnd - CGFloat(digits.count) * metrics.offsetDigitWidth
    symbols += digits.enumerated().map { index, digit in
      PlacedSymbol(
        symbol: .digit(digit), style: .offset,
        x: start + CGFloat(index) * metrics.offsetDigitWidth)
    }
    if let marker = row.change?.marker {
      symbols.append(
        PlacedSymbol(
          symbol: .mark(marker), style: .mark,
          x: metrics.gutterWidth - (Theme.markerSlotWidth + metrics.characterWidth) / 2))
    }
  }

  private mutating func addBytes(of row: HexRow, metrics: HexMetrics) {
    let digitInset = (metrics.byteCellWidth - 2 * metrics.characterWidth) / 2
    let characterInset = (metrics.characterCellWidth - metrics.characterWidth) / 2
    for (index, cell) in row.cells.enumerated() {
      guard case .byte(let byte, let isHighlighted) = cell else { continue }
      let digitX = metrics.byteX(index) + digitInset
      // On the fill of the selection, the quieter color would be too weak to read.
      let quietStyle: Style = row.selection?.cells.contains(index) == true ? .byte : .quietByte
      let digitStyle: Style = isHighlighted ? .changedByte : byte == 0 ? quietStyle : .byte
      let characterStyle: Style =
        isHighlighted ? .changedByte : HexGlyphs.printable.contains(byte) ? .byte : quietStyle
      symbols += [
        PlacedSymbol(symbol: .digit(Int(byte >> 4)), style: digitStyle, x: digitX),
        PlacedSymbol(
          symbol: .digit(Int(byte & 0xF)), style: digitStyle, x: digitX + metrics.characterWidth),
        PlacedSymbol(
          symbol: .character(byte), style: characterStyle,
          x: metrics.characterX(index) + characterInset),
      ]
    }
  }
}

extension CGRect {
  /// The part of the rectangle from `start` to `end` across.
  fileprivate func part(from start: CGFloat, to end: CGFloat) -> CGRect {
    CGRect(x: start, y: minY, width: end - start, height: height)
  }
}

extension [HexRow.Cell] {
  /// The longest runs of neighboring cells for which `isIncluded` holds.
  fileprivate func ranges(where isIncluded: (HexRow.Cell) -> Bool) -> [Range<Int>] {
    indices.filter { isIncluded(self[$0]) }.reduce(into: []) { ranges, index in
      if let last = ranges.last, last.upperBound == index {
        ranges[ranges.count - 1] = last.lowerBound..<index + 1
      } else {
        ranges.append(index..<index + 1)
      }
    }
  }
}
