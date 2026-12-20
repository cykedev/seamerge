import AppKit

/// The part of a laid-out line that lies within a span of its width, drawn in place of the whole
/// line where most of the line lies out of view.
///
/// TextKit draws a line whole, every glyph of it, however little of it the surface of its
/// fragment holds: a line thousands of characters long costs as much to draw as all of them,
/// each time a row of it comes into view. The part typesets the line again with Core Text, as
/// TextKit does, and draws only the glyphs that reach into the span, each where the line has it.
/// That costs a fraction of drawing the whole line.
///
/// There is a part only where it draws the same pixels as the line: for a line that holds its
/// whole paragraph, so that a wrapped line, whose indent, tab stops and writing direction depend
/// on the lines before it, is drawn by TextKit; and without glyphs in color, such as emoji, which
/// Core Text renders a little differently.
struct LinePart {
  /// The characters of the line, typeset.
  private let typeset: CTLine

  /// The span of the line whose glyphs the part draws, in points from the start of the line,
  /// widened so that glyphs whose ink reaches beyond their advance into the span are drawn too.
  private let span: ClosedRange<CGFloat>

  /// How far beyond the span the part still draws a glyph.
  private static let reach: CGFloat = 32

  /// The part of `line` across `span`, in points from the start of the line, or `nil` if the
  /// line lies within the span or a part would not draw it the same.
  init?(of line: NSTextLineFragment, across span: Range<CGFloat>) {
    let range = line.characterRange
    guard range.length > 0, range == NSRange(location: 0, length: line.attributedString.length),
      span.lowerBound > 0 || line.typographicBounds.width > span.upperBound,
      !Self.mayHaveColorGlyphs(line.attributedString.string as NSString)
    else { return nil }
    let typeset = CTLineCreateWithAttributedString(line.attributedString)
    guard !Self.hasColorGlyphs(typeset) else { return nil }
    self.typeset = typeset
    self.span = (span.lowerBound - Self.reach)...(span.upperBound + Self.reach)
  }

  /// Whether `text` may show glyphs in color: whether it holds a character that shows as emoji
  /// by default, or the selector that asks for one.
  ///
  /// It spares typesetting a line that would not get a part; ``hasColorGlyphs(_:)`` decides.
  /// Foundation finds the few blocks where such characters lie at the speed of a search, and
  /// their Unicode properties tell emoji from other characters there, so that rare ideographs,
  /// mathematical letters or box drawing keep their part.
  private static func mayHaveColorGlyphs(_ text: NSString) -> Bool {
    var start = 0
    while start < text.length {
      let found = text.rangeOfCharacter(
        from: emojiBlocks, range: NSRange(location: start, length: text.length - start))
      guard found.location != NSNotFound else { return false }
      if let scalar = text.substring(with: found).unicodeScalars.first,
        scalar.properties.isEmojiPresentation || scalar == "\u{FE0F}"
      {
        return true
      }
      start = NSMaxRange(found)
    }
    return false
  }

  /// The blocks that hold every character shown as emoji by default, and the selector that asks
  /// for an emoji.
  private static let emojiBlocks: CharacterSet = {
    var blocks = CharacterSet(charactersIn: "\u{FE0F}")
    blocks.insert(charactersIn: "\u{231A}"..."\u{2BFF}")
    blocks.insert(charactersIn: "\u{1F000}"..."\u{1FAFF}")
    return blocks
  }()

  /// Whether a run of `typeset` is set in a font of glyphs in color.
  private static func hasColorGlyphs(_ typeset: CTLine) -> Bool {
    let runs = CTLineGetGlyphRuns(typeset) as? [CTRun] ?? []
    return runs.contains { run in
      let attributes = CTRunGetAttributes(run) as NSDictionary
      guard let font = attributes[NSAttributedString.Key.font] as? NSFont else { return false }
      return CTFontGetSymbolicTraits(font as CTFont).contains(.traitColorGlyphs)
    }
  }

  /// Draws the part into `context`, flipped as a view draws, where `line` would draw it at
  /// `point`.
  func draw(of line: NSTextLineFragment, at point: CGPoint, in context: CGContext) {
    context.saveGState()
    defer { context.restoreGState() }
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: point.x + line.glyphOrigin.x, y: point.y + line.glyphOrigin.y)
    guard let runs = CTLineGetGlyphRuns(typeset) as? [CTRun] else { return }
    for run in runs {
      if let glyphs = glyphs(of: run) {
        CTRunDraw(run, context, glyphs)
      }
    }
  }

  /// The glyphs of `run` that reach into the span, which lie next to each other in the run
  /// whichever way it runs, or `nil` if none does.
  private func glyphs(of run: CTRun) -> CFRange? {
    let count = CTRunGetGlyphCount(run)
    guard count > 0 else { return nil }
    var positions = [CGPoint](repeating: .zero, count: count)
    var advances = [CGSize](repeating: .zero, count: count)
    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
    CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)
    var first: Int?
    var last = 0
    for index in 0..<count {
      let start = positions[index].x
      let end = start + advances[index].width
      guard span.overlaps(min(start, end)...max(start, end)) else { continue }
      first = first ?? index
      last = index
    }
    return first.map { CFRange(location: $0, length: last - $0 + 1) }
  }
}
