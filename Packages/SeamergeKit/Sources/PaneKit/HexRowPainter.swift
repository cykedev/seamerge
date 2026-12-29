import AppKit

/// Draws the rows of a hex pane, one after the other, in one pass.
struct HexRowPainter {
  private let theme: Theme
  private let metrics: HexMetrics
  private let glyphs: HexGlyphSet

  /// Whether the pane has the focus in the key window, which the gutter of the current change
  /// shows in the accent color.
  private let hasFocus: Bool

  private let context: CGContext

  /// The colors of the bytes and of what is quieter, as the appearance that is drawn in has them:
  /// most of a pane stands in them, so they are resolved once rather than for every row.
  private let textColor: CGColor
  private let quietColor: CGColor

  /// Creates the painter of a pass that draws into `context`.
  init(
    theme: Theme, metrics: HexMetrics, glyphs: HexGlyphSet, hasFocus: Bool, context: CGContext
  ) {
    self.theme = theme
    self.metrics = metrics
    self.glyphs = glyphs
    self.hasFocus = hasFocus
    self.context = context
    textColor = Theme.textColor.cgColor
    quietColor = theme.lineNumberColor.cgColor
  }

  /// Draws `row` across `rect`.
  func draw(_ row: HexRow, in rect: CGRect) {
    let drawing = HexRowDrawing(
      row, in: rect, metrics: metrics, underlinesChangedBytes: theme.differentiatesWithoutColor)
    if let change = row.change {
      for area in drawing.areas {
        fill(area, change: change)
      }
      drawHatching(in: drawing.hatchedRects)
    }
    var runs: [HexRowDrawing.Style: HexGlyphRun] = [:]
    for placed in drawing.symbols {
      let glyphs = glyphs(for: placed.style, change: row.change)
      runs[placed.style, default: HexGlyphRun()].add(glyphs.glyph(of: placed.symbol), at: placed.x)
    }
    for (style, run) in runs {
      glyphs(for: style, change: row.change).draw(
        run, in: color(for: style, change: row.change), baseline: rect.minY + theme.baseline,
        context: context)
    }
  }

  private func fill(_ area: HexRowDrawing.Area, change: HexRow.Change) {
    if area.fill == .currentCell {
      // The cell stands on the background, not on the tint of the row.
      context.setFillColor(Theme.backgroundColor.cgColor)
      context.fill(area.rect)
    }
    guard let color = color(for: area.fill, change: change) else { return }
    context.setFillColor(color.cgColor)
    context.fill(area.rect)
  }

  private func color(for fill: HexRowDrawing.Fill, change: HexRow.Change) -> NSColor? {
    switch fill {
    case .row, .missingBytes:
      theme.rowFill(
        for: change.style, isFiller: fill == .missingBytes, isCurrent: change.isCurrent)
    case .changedBytes: theme.runFill(for: change.style, isCurrent: change.isCurrent)
    case .underline: Theme.textColor
    case .currentCell: theme.currentCellFill(for: change.style, isEmphasized: hasFocus)
    case .bar: theme.blockBarColor(for: change.style)
    }
  }

  /// The glyphs of the font that symbols of `style` stand in; an offset on a cell in the color of
  /// its side is semibold.
  private func glyphs(for style: HexRowDrawing.Style, change: HexRow.Change?) -> HexGlyphs {
    switch style {
    case .offset:
      change?.isCurrent == true && !hasFocus ? glyphs.currentOffsets : glyphs.offsets
    case .changedByte: glyphs.changedBytes
    case .mark, .byte, .quietByte: glyphs.bytes
    }
  }

  /// The color of symbols of `style`: on the filled cell of the current change, the offset and the
  /// mark take the color of its content.
  private func color(for style: HexRowDrawing.Style, change: HexRow.Change?) -> CGColor {
    switch style {
    case .offset, .mark:
      guard let change else { return quietColor }
      guard !change.isCurrent else {
        return Theme.currentCellContentColor(isEmphasized: hasFocus).cgColor
      }
      return style == .offset ? quietColor : theme.markerColor(for: change.style).cgColor
    case .byte, .changedByte: return textColor
    case .quietByte: return quietColor
    }
  }

  /// Draws fine diagonal lines across `parts`, which run on from row to row.
  private func drawHatching(in parts: [CGRect]) {
    guard !parts.isEmpty else { return }
    context.saveGState()
    defer { context.restoreGState() }
    context.clip(to: parts)
    let spacing = Theme.hatchingSpacing
    for part in parts {
      // Each line keeps the sum of its coordinates, a multiple of the spacing.
      var sum = ((part.minX + part.minY) / spacing).rounded(.down) * spacing
      while sum < part.maxX + part.maxY {
        context.move(to: CGPoint(x: sum - part.minY, y: part.minY))
        context.addLine(to: CGPoint(x: sum - part.maxY, y: part.maxY))
        sum += spacing
      }
    }
    context.setStrokeColor(theme.hatchingColor.cgColor)
    context.setLineWidth(Theme.hatchingWidth)
    context.strokePath()
  }
}
