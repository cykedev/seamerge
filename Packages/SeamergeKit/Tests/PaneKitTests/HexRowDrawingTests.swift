import AppKit
import Testing

@testable import PaneKit

/// What a row of bytes draws: which digits and characters stand where and in which style, what is
/// filled and hatched, and, where only the picture shows it, that the painter draws it so.
@MainActor
@Suite struct HexRowDrawingTests {
  private static let theme = Theme()
  private static let metrics = HexMetrics(theme: theme, bytesPerRow: 8, offsetDigitCount: 4)
  private static let rect = CGRect(x: 0, y: 40, width: 400, height: 20)

  /// Two bytes that differ, two missing ones, and three that are the same: an `A`, a zero and a
  /// byte without a character.
  private static let cells: [HexRow.Cell] = [
    .byte(0x04, isHighlighted: true), .byte(0x7E, isHighlighted: true), .missing, .missing,
    .byte(0x41, isHighlighted: false), .byte(0, isHighlighted: false),
    .byte(0xF3, isHighlighted: false),
  ]

  private static func drawing(
    offset: Int? = 0xAB0, cells: [HexRow.Cell] = cells, marker: Marker? = .changed,
    isCurrent: Bool = false, differsWithoutColor: Bool = false
  ) -> HexRowDrawing {
    HexRowDrawing(
      HexRow(
        offset: offset, cells: cells,
        change: HexRow.Change(marker: marker, style: .tinted(.a), isCurrent: isCurrent)),
      in: rect, metrics: metrics, differsWithoutColor: differsWithoutColor)
  }

  /// The symbols of `drawing` in `style` within `columns`, from left to right, as text.
  private static func text(
    _ style: HexRowDrawing.Style, of drawing: HexRowDrawing, in columns: Range<CGFloat>
  ) -> String {
    drawing.symbols.filter { $0.style == style && columns.contains($0.x) }
      .sorted { $0.x < $1.x }.map { placed in
        switch placed.symbol {
        case .digit(let digit): String(digit, radix: 16, uppercase: true)
        case .character(let byte): String(UnicodeScalar(byte))
        case .mark(let marker): marker.character
        }
      }.joined()
  }

  private static let gutter = 0..<metrics.gutterWidth
  /// A symbol may begin a little before its cell, so the columns part between them.
  private static let bytes = metrics.gutterWidth..<metrics.characterX(0) - 4
  private static let characters = metrics.characterX(0) - 4..<metrics.rowWidth

  // MARK: What is drawn

  @Test func offsetBytesAndCharactersStandInTheirColumnsAndStyles() {
    let drawing = Self.drawing()

    #expect(Self.text(.offset, of: drawing, in: Self.gutter) == "0AB0")
    #expect(Self.text(.mark, of: drawing, in: Self.gutter) == "~")
    #expect(Self.text(.changedByte, of: drawing, in: Self.bytes) == "047E")
    #expect(Self.text(.byte, of: drawing, in: Self.bytes) == "41F3")
    #expect(Self.text(.quietByte, of: drawing, in: Self.bytes) == "00")
    #expect(Self.text(.changedByte, of: drawing, in: Self.characters) == "\u{4}~")
    #expect(Self.text(.byte, of: drawing, in: Self.characters) == "A")
    #expect(Self.text(.quietByte, of: drawing, in: Self.characters) == "\0\u{F3}")
    #expect(drawing.symbols.count == 5 + 5 * 3)
  }

  @Test func symbolsStandWithinTheCellsOfTheirBytes() {
    let drawing = Self.drawing()
    let metrics = Self.metrics

    for (index, cell) in Self.cells.enumerated() {
      guard case .byte(let byte, _) = cell else { continue }
      let byteCell = metrics.byteX(index)..<metrics.byteX(index) + metrics.byteCellWidth
      let characterCell = metrics.characterX(index) - 1..<metrics.characterX(index + 1)
      let digits = drawing.symbols.filter { byteCell.contains($0.x) }.map(\.symbol)
      #expect(digits == [.digit(Int(byte >> 4)), .digit(Int(byte & 0xF))])
      #expect(
        drawing.symbols.contains {
          $0.symbol == .character(byte) && characterCell.contains($0.x)
        })
    }
  }

  @Test func offsetsAreAsLongAsTheyNeedAndEndAtOnePlace() {
    for (offset, digits) in [(0, "0000"), (0x10, "0010"), (0x12_3456, "123456")] {
      let drawing = Self.drawing(offset: offset, marker: nil)
      #expect(Self.text(.offset, of: drawing, in: -50..<Self.metrics.gutterWidth) == digits)
      let last = drawing.symbols.last { $0.style == .offset }
      #expect(
        abs((last?.x ?? 0) + Self.metrics.offsetDigitWidth - Self.metrics.offsetEnd) < 0.01)
    }
  }

  @Test func changedAndMissingBytesHaveTheirFillsInBothColumns() {
    let drawing = Self.drawing()
    let (changed, missing) = (
      Self.metrics.parts(of: 0..<2, in: Self.rect), Self.metrics.parts(of: 2..<4, in: Self.rect)
    )
    func rects(_ fill: HexRowDrawing.Fill) -> [CGRect] {
      drawing.areas.filter { $0.fill == fill }.map(\.rect)
    }

    #expect(rects(.changedBytes) == changed)
    #expect(rects(.missingBytes) == missing && drawing.hatchedRects == missing)
    // The tint of the row and that of the missing bytes cover the row once.
    let covered = (rects(.row) + missing).sorted { $0.minX < $1.minX }
    #expect(covered.first?.minX == 0 && covered.last?.maxX == Self.rect.maxX)
    #expect(zip(covered, covered.dropFirst()).allSatisfy { $0.maxX == $1.minX })
    #expect(rects(.underline).isEmpty)
    #expect(rects(.bar) == [CGRect(x: 0, y: 40, width: Theme.blockBarWidth, height: 20)])
  }

  @Test func currentChangeFillsTheCellOfItsOffset() {
    let drawing = Self.drawing(isCurrent: true)

    #expect(drawing.areas.last?.fill == .currentCell)
    #expect(drawing.areas.last?.rect.width == Self.metrics.gutterWidth)
    #expect(!drawing.areas.contains { $0.fill == .bar })
  }

  @Test func changedBytesAreUnderlinedWhereTheyMustDifferWithoutColor() {
    let lines = Self.drawing(differsWithoutColor: true).areas.filter { $0.fill == .underline }

    #expect(lines.map(\.rect.width) == Self.metrics.parts(of: 0..<2, in: Self.rect).map(\.width))
    #expect(lines.allSatisfy { $0.rect.maxY == Self.rect.maxY && $0.rect.height == 2 })
  }

  @Test func rowOutsideAChangeHasSymbolsAlone() {
    let drawing = HexRowDrawing(
      HexRow(offset: 0, cells: [.byte(1, isHighlighted: false)]), in: Self.rect,
      metrics: Self.metrics, differsWithoutColor: true)

    #expect(drawing.areas.isEmpty && drawing.hatchedRects.isEmpty)
    #expect(drawing.symbols.count == 4 + 3)
  }

  /// The selection fills the cells in the column where the user selected, and quieter those of the
  /// other column.
  ///
  /// On the other side, both are quiet. The line below bytes that differ stays above.
  @Test func selectionFillsItsCellsInBothColumns() {
    func drawing(_ column: HexColumn?) -> HexRowDrawing {
      HexRowDrawing(
        HexRow(
          offset: 0xAB0, cells: Self.cells,
          change: HexRow.Change(marker: nil, style: .tinted(.a), isCurrent: false),
          selection: HexRow.Selection(cells: 1..<6, column: column)), in: Self.rect,
        metrics: Self.metrics, differsWithoutColor: true)
    }
    func rects(_ fill: HexRowDrawing.Fill, _ drawing: HexRowDrawing) -> [CGRect] {
      drawing.areas.filter { $0.fill == fill }.map(\.rect)
    }
    let parts = Self.metrics.parts(of: 1..<6, in: Self.rect)

    let bytes = drawing(.bytes)
    #expect(rects(.selection, bytes) == [parts[0]] && rects(.selectedPlace, bytes) == [parts[1]])
    let characters = drawing(.characters)
    #expect(rects(.selection, characters) == [parts[1]])
    #expect(rects(.selection, drawing(nil)).isEmpty && rects(.selectedPlace, drawing(nil)) == parts)
    let fills = bytes.areas.map(\.fill)
    #expect(fills.lastIndex(of: .changedBytes) ?? 0 < fills.firstIndex(of: .selection) ?? 0)
    #expect(fills.lastIndex(of: .selectedPlace) ?? 9 < fills.firstIndex(of: .underline) ?? 0)
    // Lines at its ends tell the column apart without color.
    #expect(rects(.selectionEdge, bytes).map(\.minX) == [parts[0].minX, parts[0].maxX - 2])
    #expect(rects(.selectionEdge, drawing(nil)).isEmpty)
    // Zeros and dots are quiet on the ground alone, not on the fill.
    #expect(Self.text(.quietByte, of: bytes, in: Self.bytes).isEmpty)
    #expect(Self.text(.quietByte, of: bytes, in: Self.characters) == "\u{F3}")
  }

  // MARK: Glyphs

  /// Each symbol has the glyph that the font gives the character that it stands for.
  @Test func glyphsAreThoseOfTheirCharacters() {
    let font = Self.theme.font
    let glyphs = HexGlyphs(font: font)
    func expected(_ text: String) -> CGGlyph {
      var units = Array(text.utf16)
      var result = [CGGlyph](repeating: 0, count: units.count)
      CTFontGetGlyphsForCharacters(font, &units, &result, units.count)
      return result[0]
    }

    for digit in 0..<16 {
      #expect(
        glyphs.glyph(of: .digit(digit)) == expected(String(digit, radix: 16, uppercase: true)))
    }
    let bytesWithAnotherGlyph = (UInt8.min...UInt8.max).filter { byte in
      let isPrintable = (0x20...0x7E).contains(byte)
      return glyphs.glyph(of: .character(byte))
        != expected(isPrintable ? String(UnicodeScalar(byte)) : "·")
    }
    #expect(bytesWithAnotherGlyph.isEmpty)
    #expect(glyphs.glyph(of: .mark(.added)) == expected("+"))
    #expect(glyphs.glyph(of: .mark(.changed)) == expected("~"))
    #expect(glyphs.glyph(of: .mark(.removed)) == expected("\u{2212}"))
  }

  @Test func changedBytesAndOffsetsHaveTheirFonts() {
    let glyphs = HexGlyphSet(theme: Self.theme)

    #expect(glyphs.changedBytes.font.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(!glyphs.bytes.font.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(glyphs.bytes.font == Self.theme.font)
    #expect(glyphs.offsets.font.pointSize == Self.theme.lineNumberFont.pointSize)
    #expect(glyphs.currentOffsets.font.pointSize == glyphs.offsets.font.pointSize)
    #expect(glyphs.currentOffsets.font != glyphs.offsets.font)
  }

  // MARK: The picture

  /// The picture of `row` alone, drawn as a pane draws it, on white.
  private func picture(
    of row: HexRow, theme: Theme = theme
  ) throws -> NSBitmapImageRep {
    let view = RowView(row: row, theme: theme, metrics: Self.metrics)
    let window = Rendering.host(view, size: CGSize(width: 400, height: theme.rowHeight))
    defer { window.close() }
    return try Rendering.bitmap(of: view)
  }

  /// How dark the pixels of `cell` among the bytes are: the darkest, and all together.
  private func ink(
    in bitmap: NSBitmapImageRep, x columns: Range<CGFloat>
  ) throws -> (darkest: CGFloat, sum: CGFloat) {
    let shades = try stride(from: columns.lowerBound, to: columns.upperBound, by: 0.5).flatMap {
      x in
      try stride(from: 1, to: Self.theme.rowHeight - 1, by: 0.5).map { y in
        1 - (try Rendering.color(in: bitmap, at: CGPoint(x: x, y: y))).luminance
      }
    }
    return (shades.max() ?? 0, shades.reduce(0, +))
  }

  private func columns(ofByte index: Int) -> Range<CGFloat> {
    Self.metrics.byteX(index)..<Self.metrics.byteX(index) + Self.metrics.byteCellWidth
  }

  @Test func zerosAreDrawnQuieterAndChangedBytesBolder() throws {
    let plain = try picture(
      of: HexRow(
        offset: 0, cells: [.byte(0x88, isHighlighted: false), .byte(0, isHighlighted: false)]))
    let byte = try ink(in: plain, x: columns(ofByte: 0))
    let zero = try ink(in: plain, x: columns(ofByte: 1))
    #expect(zero.darkest < byte.darkest - 0.05)

    // The same byte once as it is and once as one that differs, both on the ground, since the
    // style of a row without a side has no fill.
    let change = HexRow.Change(marker: nil, style: .unchanged, isCurrent: false)
    let changed = try picture(
      of: HexRow(offset: 0, cells: [.byte(0x88, isHighlighted: true)], change: change))
    #expect(try ink(in: changed, x: columns(ofByte: 0)).sum > byte.sum * 1.1)
  }

  @Test func missingBytesAreHatchedAndTheMarkIsDrawn() throws {
    let bitmap = try picture(
      of: HexRow(
        offset: 0, cells: [.missing, .missing, .byte(0, isHighlighted: false)],
        change: HexRow.Change(marker: .added, style: .tinted(.b), isCurrent: false)))
    let shades = try stride(from: 0, to: 30, by: 0.5).map { distance in
      (try Rendering.color(
        in: bitmap, at: CGPoint(x: Self.metrics.byteX(0) + distance, y: 10))).luminance
    }
    #expect((shades.max() ?? 0) - (shades.min() ?? 0) > 0.05)

    let slot = Self.metrics.gutterWidth - Theme.markerSlotWidth..<Self.metrics.gutterWidth
    let beside = Self.metrics.gutterWidth..<Self.metrics.gutterWidth + 8
    #expect(
      try ink(in: bitmap, x: slot).darkest > ink(in: bitmap, x: beside).darkest + 0.2)
  }

  @Test func currentCellAndUnderlineAreDrawn() throws {
    let row = { isCurrent in
      HexRow(
        offset: 0, cells: [.byte(0x88, isHighlighted: true)],
        change: HexRow.Change(marker: nil, style: .tinted(.a), isCurrent: isCurrent))
    }
    let corner = CGPoint(x: 6, y: 1)
    let current = try Rendering.color(in: try picture(of: row(true)), at: corner)
    let other = try Rendering.color(in: try picture(of: row(false)), at: corner)
    #expect(current.luminance < other.luminance - 0.2)

    let bottom = CGPoint(x: Self.metrics.byteX(0) + 1, y: Self.theme.rowHeight - 1)
    let plain = try Rendering.color(in: try picture(of: row(false)), at: bottom)
    let underlined = try Rendering.color(
      in: try picture(of: row(false), theme: Theme(differentiatesWithoutColor: true)), at: bottom)
    #expect(plain.luminance > 0.3 && underlined.luminance < 0.05)
  }

  /// Draws one row.
  private final class RowView: NSView {
    private let row: HexRow
    private let theme: Theme
    private let metrics: HexMetrics

    init(row: HexRow, theme: Theme, metrics: HexMetrics) {
      self.row = row
      self.theme = theme
      self.metrics = metrics
      super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
      NSColor.white.setFill()
      bounds.fill()
      guard let context = NSGraphicsContext.current?.cgContext else { return }
      HexRowPainter(
        theme: theme, metrics: metrics, glyphs: HexGlyphSet(theme: theme), hasFocus: false,
        context: context
      ).draw(row, in: CGRect(x: 0, y: 0, width: bounds.width, height: theme.rowHeight))
    }
  }
}
