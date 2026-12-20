import AppKit

/// The bar of toggles of one block as the decision column draws it: a capsule of three equal
/// segments, A, the base and B, parted by hairlines, in the slots of ``DecisionColumnLayout``.
///
/// A segment whose input is not taken shows its sign alone, quiet; one that the merge took is
/// lightly tinted in the color of its side, with its sign in that color; one that the user chose
/// is filled in that color. Where the user chose only some of its lines, the sign stays whole in
/// the color of its side, and a band in that color fills the segment below the sign only, edged
/// by a line in the color of the sign. The sign is the letter of A or B, a ring for the base,
/// and a trash can for a side that removed the lines. While the block is an open conflict, the
/// whole bar is tinted red and outlined in red, the outline dashed where marks must differ in
/// shape too.
@MainActor
struct DecisionBar {
  /// One segment of the bar.
  struct Segment {
    var slot: DecisionColumnLayout.Slot
    var role: ColorRole
    var face: DecisionToggleButton.Face
    /// Whether taking the input removes the lines of the block.
    var removesLines: Bool
  }

  /// The segments of the inputs that take part, in any order.
  var segments: [Segment]

  /// Whether the block is a conflict that awaits a decision.
  var isOpenConflict: Bool

  /// The colors of the column.
  var theme: Theme

  /// The signs of the bar as images, kept by its row across drawings.
  var symbols: SymbolImages

  /// Where the parts of the row stand, for the rows of the text of `theme`.
  var layout: DecisionColumnLayout {
    DecisionColumnLayout(theme: theme)
  }

  /// Draws the bar into the row of its block, with its edges on whole pixels at `scale`.
  func draw(at scale: CGFloat) {
    let bar = layout.barRect
    let capsule = NSBezierPath(
      roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2)
    if isOpenConflict,
      let tint = theme.rowFill(for: .tinted(.conflict), isFiller: false, isCurrent: false)
    {
      tint.setFill()
      capsule.fill()
    }
    NSGraphicsContext.saveGraphicsState()
    capsule.addClip()
    for segment in segments {
      guard let fill = fill(for: segment) else { continue }
      fill.setFill()
      let filled = filledRect(of: segment, at: scale)
      filled.fill()
      if segment.face == .chosenInPart {
        // On whole pixels, so that the line is as sharp as the hairlines between the segments.
        let width = max((Theme.partialFillEdgeWidth * scale).rounded(), 1) / scale
        theme.symbolColor(for: segment.role).setFill()
        CGRect(x: filled.minX, y: filled.minY, width: filled.width, height: width).fill()
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    let hairline = 1 / scale
    theme.toggleSeparatorColor.setFill()
    for slot in [DecisionColumnLayout.Slot.base, .b] {
      let x = layout.frame(of: slot).minX
      CGRect(x: x - hairline, y: bar.minY, width: hairline, height: bar.height).fill()
    }
    drawOutline(of: bar, at: scale)
    for segment in segments {
      drawSign(of: segment, color: signColor(of: segment), at: scale)
    }
  }

  /// The part of the bar that the segment in `slot` covers.
  private func segmentRect(of slot: DecisionColumnLayout.Slot) -> CGRect {
    let bar = layout.barRect
    let frame = layout.frame(of: slot)
    return CGRect(x: frame.minX, y: bar.minY, width: frame.width, height: bar.height)
  }

  /// The part of its segment that `segment` fills: all of it, or where only some of its lines
  /// are chosen, the band below its sign, which starts a little below the baseline of the
  /// letters, on a whole pixel at `scale`, so that it never touches the sign.
  private func filledRect(of segment: Segment, at scale: CGFloat) -> CGRect {
    let rect = segmentRect(of: segment.slot)
    guard segment.face == .chosenInPart else { return rect }
    let baseline = rect.midY + Self.font(of: layout).capHeight / 2
    let top = ((baseline + Theme.partialBandGap) * scale).rounded(.up) / scale
    return CGRect(x: rect.minX, y: top, width: rect.width, height: max(rect.maxY - top, 0))
  }

  /// The fill of `segment`: the color of its side where chosen, the tint of the rows of its side
  /// where the merge took it, none where it is off.
  private func fill(for segment: Segment) -> NSColor? {
    switch segment.face {
    case .off: nil
    case .automatic:
      theme.rowFill(for: Self.style(of: segment.role), isFiller: false, isCurrent: true)
    case .chosen, .chosenInPart: theme.chosenFill(for: segment.role)
    }
  }

  /// The color of the sign of `segment` on its fill; where only some lines are chosen, on the
  /// part of the segment above the band, which is not filled.
  private func signColor(of segment: Segment) -> NSColor {
    switch segment.face {
    case .off: theme.offToggleLabelColor
    case .automatic, .chosenInPart: theme.symbolColor(for: segment.role)
    case .chosen: theme.chosenSignColor(for: segment.role)
    }
  }

  /// Draws the outline of the bar within its edge, so that every bar has the same contour: a
  /// hairline as strong as the edges of the blocks, which an open conflict draws red and thicker
  /// inwards, dashed where marks must differ in shape too, on top of the hairline that keeps the
  /// contour whole.
  private func drawOutline(of bar: CGRect, at scale: CGFloat) {
    func stroke(width: CGFloat, color: NSColor, dashed: Bool = false) {
      // The line is centered on the path, so the path lies half its width inside the edge.
      let inset = bar.insetBy(dx: width / 2, dy: width / 2)
      let outline = NSBezierPath(
        roundedRect: inset, xRadius: inset.height / 2, yRadius: inset.height / 2)
      outline.lineWidth = width
      if dashed {
        outline.setLineDash(
          Theme.openConflictOutlineDash, count: Theme.openConflictOutlineDash.count, phase: 0)
      }
      color.setStroke()
      outline.stroke()
    }
    let isDashed = isOpenConflict && theme.differentiatesWithoutColor
    stroke(
      width: 1 / scale,
      color: isOpenConflict && !isDashed
        ? theme.symbolColor(for: .conflict) : theme.toggleOutlineColor)
    guard isOpenConflict else { return }
    stroke(
      width: max((Theme.openConflictOutlineWidth * scale).rounded(), 1) / scale,
      color: theme.symbolColor(for: .conflict), dashed: isDashed)
  }

  /// Draws the sign of `segment` in `color` in the middle of its part of the bar: the trash can
  /// where its side removed the lines, a ring for the base, or else the letter.
  private func drawSign(of segment: Segment, color: NSColor, at scale: CGFloat) {
    let rect = segmentRect(of: segment.slot)
    let font = Self.font(of: layout)
    let symbol: NSImage? =
      if segment.removesLines {
        symbols.image(
          named: "trash", pointSize: font.pointSize - Theme.trashSymbolSizeReduction,
          scale: .small, color: color)
      } else if segment.role == .base {
        symbols.image(
          named: "circle", pointSize: font.pointSize - Theme.baseSymbolSizeReduction,
          scale: .medium, color: color)
      } else {
        nil
      }
    if let symbol {
      let size = symbol.size
      // A sign stands on the capitals of the letters beside it: its alignment rectangle, whose
      // origin is at the bottom, spans from the baseline to the capitals. Like the letters, it
      // is left where it lies between pixels: its ink is smoothed.
      let middleFromTop = size.height - symbol.alignmentRect.midY
      symbol.draw(
        in: CGRect(
          x: ((rect.midX - size.width / 2) * scale).rounded() / scale,
          y: rect.midY - middleFromTop, width: size.width, height: size.height))
      return
    }
    let label = NSAttributedString(
      string: DecisionToggleButton.name(of: segment.role),
      attributes: [.font: font, .foregroundColor: color])
    // Centered on the capitals, which leave more room above them than below for accents; without
    // the line fragment option, the origin of the rectangle is the baseline.
    let width = label.size().width
    label.draw(
      with: CGRect(
        x: ((rect.midX - width / 2) * scale).rounded() / scale,
        y: rect.midY + font.capHeight / 2, width: width, height: font.ascender - font.descender),
      options: [])
  }

  /// The tint that the rows of `role` take.
  private static func style(of role: ColorRole) -> BlockStyle {
    role == .base ? .original : .tinted(role)
  }

  /// The font of the letters on a bar of `layout`.
  static func font(of layout: DecisionColumnLayout) -> NSFont {
    .systemFont(ofSize: layout.letterSize, weight: .medium)
  }
}
