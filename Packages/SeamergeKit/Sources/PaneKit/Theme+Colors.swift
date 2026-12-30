package import AppKit

extension Theme {
  /// The color behind the text and the gutter.
  package static var backgroundColor: NSColor { .textBackgroundColor }

  /// The color of the line below the header of the pane with the keyboard focus: the color of
  /// the focus rings of the system.
  package static var focusIndicatorColor: NSColor { .keyboardFocusIndicatorColor }

  /// The color of the code.
  package static var textColor: NSColor { .textColor }

  /// The color of the line numbers and marks on the gutter cells of the current block, as text
  /// on a selection of content.
  package static func currentCellContentColor(isEmphasized: Bool) -> NSColor {
    isEmphasized ? .alternateSelectedControlTextColor : .labelColor
  }

  /// The colors of the mark of a selected line in the gutter: the mark takes the color of the
  /// numbers around it and the number on it the color of the ground around it, so that the two
  /// trade places.
  ///
  /// On the cells that the accent color fills, the mark is white with a rim and number in the
  /// ink of the light look, whatever the accent: every color stands at least 4.5:1 apart from
  /// white or from that ink.
  ///
  /// - Parameters:
  ///   - isCurrent: Whether the line belongs to the current block, whose cells are filled.
  ///   - isEmphasized: Whether the pane has the focus in the key window.
  package func selectionMarkColors(isCurrent: Bool, isEmphasized: Bool) -> SelectionMarkColors {
    switch (isCurrent, isEmphasized) {
    case (true, true):
      let ink = color { _, appearance in
        NSColor.labelColor.resolved(in: NSAppearance(named: .aqua) ?? appearance)
      }
      return SelectionMarkColors(
        mark: Self.currentCellContentColor(isEmphasized: true), rim: ink, number: ink)
    case (true, false):
      return SelectionMarkColors(
        mark: Self.currentCellContentColor(isEmphasized: false), rim: nil,
        number: Self.backgroundColor)
    case (false, _):
      return SelectionMarkColors(mark: lineNumberColor, rim: nil, number: Self.backgroundColor)
    }
  }

  /// The color of marks that say something without a role: the ring of an ignored difference
  /// and the mark of a resolved conflict.
  package static var secondaryMarkColor: NSColor { .secondaryLabelColor }

  /// The color of a mark of a control that takes no presses for now.
  static var disabledMarkColor: NSColor { .tertiaryLabelColor }

  /// The color of the line numbers: quieter than the code, yet as legible as any text.
  package var lineNumberColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.lineNumberOpacity[appearance])
    }
  }

  /// The color of the hatching where a side has no bytes for those of the other.
  package var hatchingColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.hatchingOpacity[appearance])
    }
  }

  /// The color of the preview of a conflict in the result: quieter than real text, yet legible
  /// on every row tint of A and B.
  package var previewTextColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.previewTextOpacity[appearance])
    }
  }

  /// The color of code of `kind`: violet for keywords, rust for strings and numbers, both apart
  /// from the four role colors, and a quiet gray for comments; each legible as text on every
  /// row tint.
  package func syntaxColor(for kind: PaneToken.Kind) -> NSColor {
    color { appearance, nsAppearance in
      switch kind {
      case .keyword: NSColor(rgb: Palette.keyword[appearance])
      case .string, .number: NSColor(rgb: Palette.literal[appearance])
      case .comment:
        NSColor.labelColor.resolved(in: nsAppearance)
          .withAlphaComponent(Palette.commentOpacity[appearance])
      }
    }
  }

  /// The color of the invisible characters: quiet beside the code, yet legible on every tint and
  /// within a selection, for which those of the current block are a step stronger.
  package func invisibleCharacterColor(isCurrent: Bool) -> NSColor {
    let values =
      isCurrent ? Palette.currentInvisibleCharacterOpacity : Palette.invisibleCharacterOpacity
    return color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance).withAlphaComponent(values[appearance])
    }
  }

  /// The fill behind the places where a line differs in a way that the comparison ignores, such
  /// as other whitespace: a pale gray, like the hollow ring of such a line in the gutter.
  package var ignoredDifferenceFill: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.ignoredDifferenceOpacity[appearance])
    }
  }

  /// The color of the spaces and tabs in a place of an ignored difference, which say what differs
  /// there.
  package var ignoredDifferenceSymbolColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.ignoredDifferenceSymbolOpacity[appearance])
    }
  }

  /// The color of the mark of a match of the search in the text: the label color, so that the
  /// shape of the mark, not a color of its own, tells it from the tints and the selection.
  package var searchMatchColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.searchMatchOpacity[appearance])
    }
  }

  /// The color of the stroke of a match in the overview bar: the label color, above the marks
  /// of the blocks.
  package var overviewMatchColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.overviewMatchOpacity[appearance])
    }
  }

  /// The tone behind the marks of the overview bar, drawn over the text background.
  package var overviewBackgroundTone: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.overviewBackgroundOpacity[appearance])
    }
  }

  /// The quiet tone of the bar of a collapsed run, drawn over the text background.
  package var collapsedRunFill: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.collapsedRunOpacity[appearance])
    }
  }

  /// The tone of the bar of a collapsed run while it is pressed, drawn over the text background.
  package var pressedCollapsedRunFill: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.pressedCollapsedRunOpacity[appearance])
    }
  }

  /// The color of the ellipsis and the label on the bar of a collapsed run: secondary beside the
  /// code, yet as legible as any text, also within a selection.
  package var collapsedRunTextColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.collapsedRunTextOpacity[appearance])
    }
  }

  /// The fill of the frame of the overview bar that shows the visible part of the text, stronger
  /// while it is `emphasized` under the pointer or dragged.
  package func visibleRegionFill(emphasized: Bool) -> NSColor {
    let values =
      emphasized ? Palette.emphasizedVisibleRegionOpacity : Palette.visibleRegionOpacity
    return color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance).withAlphaComponent(values[appearance])
    }
  }

  /// The outline of the frame of the overview bar that shows the visible part of the text,
  /// stronger while it is `emphasized` under the pointer or dragged.
  package func visibleRegionOutline(emphasized: Bool) -> NSColor {
    let values =
      emphasized
      ? Palette.emphasizedVisibleRegionOutlineOpacity : Palette.visibleRegionOutlineOpacity
    return color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance).withAlphaComponent(values[appearance])
    }
  }

  /// The color of the mark of a block of `style` in the overview bar: the color of the side
  /// whose text the rows hold, a neutral tone for text typed by hand, each toned down toward the
  /// tint of the rows; only an open conflict keeps the full symbol value, so that it alone
  /// stands out in the bar.
  package func overviewMarkColor(for style: BlockStyle) -> NSColor {
    let full = fullOverviewMarkColor(for: style)
    guard style != .tinted(.conflict) else { return full }
    return color { appearance, nsAppearance in
      full.resolved(in: nsAppearance).withAlphaComponent(
        full.resolved(in: nsAppearance).alphaComponent * Palette.overviewMarkOpacity[appearance])
    }
  }

  private func fullOverviewMarkColor(for style: BlockStyle) -> NSColor {
    switch style {
    case .tinted(let role): symbolColor(for: role)
    case .original: symbolColor(for: .base)
    case .combined:
      color { appearance, _ in
        NSColor(rgb: Palette.symbol(of: .a)[appearance])
          .blended(withFraction: 0.5, of: NSColor(rgb: Palette.symbol(of: .b)[appearance]))
          ?? NSColor(rgb: Palette.symbol(of: .a)[appearance])
      }
    case .unchanged, .handwritten: Self.secondaryMarkColor
    }
  }

  /// The color of the outline of the bar of toggles, as strong as the edges of the blocks
  /// beside it.
  package var toggleOutlineColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.toggleOutlineOpacity[appearance])
    }
  }

  /// The color of the hairlines between the segments of the bar of toggles, a step quieter
  /// than its outline.
  package var toggleSeparatorColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.toggleSeparatorOpacity[appearance])
    }
  }

  /// The color of the sign of a toggle that is off: secondary, so that a column of many blocks
  /// stays quiet and the inputs that are taken stand out, yet legible as a sign.
  package var offToggleLabelColor: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.offToggleLabelOpacity[appearance])
    }
  }

  /// The fill of a chosen segment of `role` in the bar of toggles and of the badge of the side:
  /// the symbol value of its side, for the base a clear yellow (``Palette/chosenBaseFill``).
  package func chosenFill(for role: ColorRole) -> NSColor {
    guard role == .base else { return symbolColor(for: role) }
    let values = Palette.chosenBaseFill
    return color { appearance, _ in NSColor(rgb: values[appearance]) }
  }

  /// The color of the sign on a chosen segment or a badge of `role`: the color of the label on
  /// a fill, and black on the yellow of the base, which carries only a dark sign.
  package func chosenSignColor(for role: ColorRole) -> NSColor {
    role == .base ? .black : filledLabelColor
  }

  /// The color of the sign on a chosen toggle: white in light appearances, black in
  /// dark ones, where the fills are light.
  package var filledLabelColor: NSColor {
    color { appearance, _ in
      switch appearance {
      case .light, .lightHighContrast: .white
      case .dark, .darkHighContrast: .black
      }
    }
  }

  /// The quiet fill behind a toggle or the reset arrow while it is pressed.
  package var pressedDecisionControlFill: NSColor {
    color { appearance, nsAppearance in
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.pressedCollapsedRunOpacity[appearance])
    }
  }

  /// The symbol value of `role`: the color of its markers, badges and toggles.
  package func symbolColor(for role: ColorRole) -> NSColor {
    let values = Palette.symbol(of: role)
    return color { appearance, _ in NSColor(rgb: values[appearance]) }
  }

  /// The color of the change marker and of the marks of removed text in a block of `style`: the
  /// color of the side that made the change.
  package func markerColor(for style: BlockStyle) -> NSColor {
    if case .tinted(let role) = style {
      return symbolColor(for: role)
    }
    return Self.secondaryMarkColor
  }

  /// The color of the mark of a conflict.
  package func color(for conflict: ConflictMarker) -> NSColor {
    switch conflict {
    case .open: symbolColor(for: .conflict)
    case .resolved: Self.secondaryMarkColor
    }
  }

  /// The fill of the gutter cells of the current block on rows of `style`: in the accent color,
  /// as a focused selection of content, while the pane has the focus in the key window; without
  /// focus a clearly stronger step of the color of the rows' side (``Palette/currentCell(of:)``),
  /// or a neutral tone where the rows have no side.
  package func currentCellFill(for style: BlockStyle, isEmphasized: Bool) -> NSColor {
    guard !isEmphasized else { return .selectedContentBackgroundColor }
    let tint = tint(for: style) ?? .quiet
    return color { appearance, nsAppearance in tint.cellColor(appearance, nsAppearance) }
  }

  /// The fill behind a row, or `nil` if the row stays on the text background.
  ///
  /// Filler rows are tinted at half the strength of their block, the rows of the current block
  /// more strongly and those of every other block more weakly, so that the current block stands
  /// out on every pane; where the block leaves a pane untinted, its rows get a quiet neutral tone
  /// while it is current.
  package func rowFill(for style: BlockStyle, isFiller: Bool, isCurrent: Bool) -> NSColor? {
    guard let tint = tint(for: style) ?? (isCurrent ? .quiet : nil) else { return nil }
    return color { appearance, nsAppearance in
      let factor = tint.rowFactor(isCurrent: isCurrent, in: appearance)
      return tint.color(appearance, nsAppearance).withAlphaComponent(
        tint.rowOpacity(appearance) * factor * (isFiller ? Palette.fillerFactor : 1))
    }
  }

  /// The color of the bar at the leading edge of the pane beside a row of `style`, or `nil` if
  /// the row stays on the text background: the color of signs in the tint of the row, so that
  /// the bar says the side of the row at full strength where its tint is faint.
  package func blockBarColor(for style: BlockStyle) -> NSColor? {
    guard let tint = tint(for: style) else { return nil }
    return color { appearance, nsAppearance in tint.symbolColor(appearance, nsAppearance) }
  }

  /// The color of the hairline at an edge between rows of `upper` and rows of `lower`, either of
  /// which may be `nil` for rows outside a changed block, or `nil` if neither is tinted.
  ///
  /// The hairline is a darker tone of the tint of the rows it borders, opaque, so that it shows
  /// against the rows on both sides, current or not; between two tints, the one that stands out
  /// more from the text background wins. Where the hairline alone shows that one block ends and
  /// the next begins, as between two blocks of the same tint, it takes the symbol value of the
  /// tint, which stands out from the rows on both sides as a sign does.
  ///
  /// - Parameter isOnlyBoundary: Whether nothing but the hairline separates the two blocks.
  package func edgeColor(
    between upper: BlockStyle?, and lower: BlockStyle?, isOnlyBoundary: Bool
  ) -> NSColor? {
    let tints = [upper, lower].compactMap { $0.flatMap(tint(for:)) }
    guard !tints.isEmpty else { return nil }
    return color { appearance, nsAppearance in
      let background = Self.backgroundColor.resolved(in: nsAppearance)
      let edges = tints.map { tint in
        if isOnlyBoundary {
          return tint.symbolColor(appearance, nsAppearance).over(background)
        }
        let opacity = min(tint.rowOpacity(appearance) * Palette.edgeFactor[appearance], 1)
        return tint.color(appearance, nsAppearance).resolved(in: nsAppearance)
          .withAlphaComponent(opacity).over(background)
      }
      return edges.max {
        abs($0.luminance - background.luminance) < abs($1.luminance - background.luminance)
      } ?? edges[0]
    }
  }

  /// The fill behind a changed run within a line of a block of `style`, drawn over the row fill,
  /// or `nil` if such runs are not highlighted.
  ///
  /// Together with the row fill of a line, the run reaches the run opacity of the palette. In the
  /// current block, whose rows are tinted more strongly, that is higher, so that the run stands
  /// out from its row at least as clearly as in any other block.
  package func runFill(for style: BlockStyle, isCurrent: Bool) -> NSColor? {
    guard let tint = tint(for: style), tint.highlightsRuns else { return nil }
    return color { appearance, nsAppearance in
      let factor = tint.rowFactor(isCurrent: isCurrent, in: appearance)
      let run = tint.runOpacity(isCurrent: isCurrent, in: appearance)
      let row = tint.rowOpacity(appearance) * factor
      let overlay = max(run - row, 0) / (1 - row)
      return tint.color(appearance, nsAppearance).withAlphaComponent(overlay)
    }
  }

  /// The fill of the selection, translucent so that the tint of a row stays visible below it:
  /// in the accent color while the pane has focus in the key window, quieter otherwise.
  package func selectionFill(isEmphasized: Bool) -> NSColor {
    color { appearance, nsAppearance in
      (isEmphasized
        ? NSColor.selectedTextBackgroundColor
        : NSColor.unemphasizedSelectedTextBackgroundColor)
        .resolved(in: nsAppearance)
        .withAlphaComponent(Palette.selectionOpacity[appearance])
    }
  }

  /// The fill of selected bytes: as ``selectionFill(isEmphasized:)``, but in a stronger accent color
  /// on the rows of the current change, where a focused selection would vanish in the tint of a side
  /// in a similar color.
  package func byteSelectionFill(isEmphasized: Bool, isCurrent: Bool) -> NSColor {
    guard isEmphasized, isCurrent else { return selectionFill(isEmphasized: isEmphasized) }
    return color { appearance, nsAppearance in
      NSColor.controlAccentColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.currentByteSelectionOpacity[appearance])
    }
  }

  /// A color that takes the value that `resolve` gives for the appearance it is drawn in, with
  /// increased contrast if the theme asks for it.
  func color(
    _ resolve: @escaping @Sendable (PaletteAppearance, NSAppearance) -> NSColor
  ) -> NSColor {
    let increasesContrast = increasesContrast
    return NSColor(name: nil) { appearance in
      resolve(PaletteAppearance(appearance, increasesContrast: increasesContrast), appearance)
    }
  }

  /// The tint that a style stands for.
  private func tint(for style: BlockStyle) -> Tint? {
    switch style {
    case .unchanged: nil
    case .tinted(.conflict): .openConflict
    case .tinted(let role): .role(role)
    case .original: .role(.base)
    case .combined: .combined
    case .handwritten: .handwritten
    }
  }
}

/// The color family that a row is tinted in, with the strength of its fill.
private enum Tint {
  case role(ColorRole)
  case openConflict
  case combined
  /// The neutral tone of the rows of the current block on a pane that the block leaves untinted.
  case quiet
  case handwritten

  /// The opaque color that the fills are derived from.
  func color(_ appearance: PaletteAppearance, _ nsAppearance: NSAppearance) -> NSColor {
    switch self {
    case .role(let role): NSColor(rgb: Palette.surface(of: role)[appearance])
    case .openConflict: NSColor(rgb: Palette.surface(of: .conflict)[appearance])
    case .combined:
      NSColor(rgb: Palette.surface(of: .a)[appearance])
        .blended(withFraction: 0.5, of: NSColor(rgb: Palette.surface(of: .b)[appearance]))
        ?? NSColor(rgb: Palette.surface(of: .a)[appearance])
    case .quiet, .handwritten: NSColor.labelColor.resolved(in: nsAppearance)
    }
  }

  /// The fill of the gutter cells of the current block on rows of the tint while the pane has no
  /// focus: the cell value of its role, or the label color at the cell opacity for neutral tints.
  func cellColor(_ appearance: PaletteAppearance, _ nsAppearance: NSAppearance) -> NSColor {
    switch self {
    case .role(let role): NSColor(rgb: Palette.currentCell(of: role)[appearance])
    case .openConflict: NSColor(rgb: Palette.currentCell(of: .conflict)[appearance])
    case .combined:
      NSColor(rgb: Palette.currentCell(of: .a)[appearance])
        .blended(withFraction: 0.5, of: NSColor(rgb: Palette.currentCell(of: .b)[appearance]))
        ?? NSColor(rgb: Palette.currentCell(of: .a)[appearance])
    case .quiet:
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.quietCellOpacity[appearance])
    case .handwritten:
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.handwrittenCellOpacity[appearance])
    }
  }

  /// The color of signs in the tint: the symbol value of its role, or the label color at the
  /// boundary opacity for neutral tints.
  func symbolColor(_ appearance: PaletteAppearance, _ nsAppearance: NSAppearance) -> NSColor {
    switch self {
    case .role(let role): NSColor(rgb: Palette.symbol(of: role)[appearance])
    case .openConflict: NSColor(rgb: Palette.symbol(of: .conflict)[appearance])
    case .combined:
      NSColor(rgb: Palette.symbol(of: .a)[appearance])
        .blended(withFraction: 0.5, of: NSColor(rgb: Palette.symbol(of: .b)[appearance]))
        ?? NSColor(rgb: Palette.symbol(of: .a)[appearance])
    case .quiet, .handwritten:
      NSColor.labelColor.resolved(in: nsAppearance)
        .withAlphaComponent(Palette.neutralBoundaryOpacity[appearance])
    }
  }

  /// The opacity of the color behind a row.
  func rowOpacity(_ appearance: PaletteAppearance) -> CGFloat {
    switch self {
    case .role(.base): Palette.rowOpacity[appearance] * Palette.baseStrength[appearance]
    case .role, .combined: Palette.rowOpacity[appearance]
    case .openConflict: Palette.rowOpacity[appearance] * Palette.openConflictStrength[appearance]
    case .quiet: Palette.quietOpacity[appearance]
    case .handwritten: Palette.handwrittenOpacity[appearance]
    }
  }

  /// How much more strongly the rows of the current block are tinted, or how much more weakly
  /// those of every other one.
  func rowFactor(isCurrent: Bool, in appearance: PaletteAppearance) -> CGFloat {
    guard isCurrent else { return Palette.otherBlockFactor[appearance] }
    return switch self {
    case .role(.base): Palette.currentBaseBlockFactor[appearance]
    case .role, .combined: Palette.currentBlockFactor[appearance]
    case .openConflict, .quiet, .handwritten: Palette.currentFaintBlockFactor
    }
  }

  /// The opacity that a changed run within the rows adds up to, row tint included.
  func runOpacity(isCurrent: Bool, in appearance: PaletteAppearance) -> CGFloat {
    guard isCurrent else { return Palette.runOpacity[appearance] }
    if case .role(.base) = self { return Palette.currentBaseRunOpacity[appearance] }
    return Palette.currentRunOpacity[appearance]
  }

  /// Whether changed runs within the rows are highlighted: on the rows of a side, not on neutral
  /// or handwritten ones.
  var highlightsRuns: Bool {
    switch self {
    case .role, .combined, .openConflict: true
    case .quiet, .handwritten: false
    }
  }
}
