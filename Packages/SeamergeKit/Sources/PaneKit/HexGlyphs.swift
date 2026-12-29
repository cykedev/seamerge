import AppKit

/// The glyphs of the fonts that a hex pane draws its rows in.
struct HexGlyphSet {
  /// Those of the bytes, and of bytes that differ, which are bold.
  let bytes: HexGlyphs
  let changedBytes: HexGlyphs

  /// Those of the offsets, and of offsets on a cell in the color of its side.
  let offsets: HexGlyphs
  let currentOffsets: HexGlyphs

  /// Looks up the glyphs of the fonts of `theme`.
  init(theme: Theme) {
    bytes = HexGlyphs(font: theme.font)
    changedBytes = HexGlyphs(font: theme.changedByteFont)
    offsets = HexGlyphs(font: theme.offsetFont(isCurrent: false))
    currentOffsets = HexGlyphs(font: theme.offsetFont(isCurrent: true))
  }
}

/// The glyphs of a font for the symbols of a row, looked up once rather than for every byte that a
/// pane draws.
struct HexGlyphs {
  /// The font of the glyphs.
  let font: NSFont
  private let digits: [CGGlyph]
  private let characters: [CGGlyph]
  private let marks: (added: CGGlyph, changed: CGGlyph, removed: CGGlyph)

  /// Looks up the glyphs of `font`.
  init(font: NSFont) {
    self.font = font
    digits = Self.glyphs(for: "0123456789ABCDEF", in: font)
    let dot = Self.glyphs(for: "\u{B7}", in: font)[0]
    let ascii = Self.glyphs(for: String(decoding: Self.printable, as: UTF8.self), in: font)
    characters = (UInt8.min...UInt8.max).map { byte in
      Self.printable.contains(byte) ? ascii[Int(byte - Self.printable.lowerBound)] : dot
    }
    let mark = { (marker: Marker) in Self.glyphs(for: marker.character, in: font)[0] }
    marks = (mark(.added), mark(.changed), mark(.removed))
  }

  /// The bytes that show as the character they stand for in ASCII; any other shows as a dot.
  static let printable: ClosedRange<UInt8> = 0x20...0x7E

  /// The glyph of `symbol`.
  func glyph(of symbol: HexRowDrawing.Symbol) -> CGGlyph {
    switch symbol {
    case .digit(let digit): digits[digit]
    case .character(let byte): characters[Int(byte)]
    case .mark(.added): marks.added
    case .mark(.changed): marks.changed
    case .mark(.removed): marks.removed
    }
  }

  /// Draws `run` in `color` with its baseline at `y` into `context`, whose coordinates count from
  /// the top.
  func draw(_ run: HexGlyphRun, in color: CGColor, baseline y: CGFloat, context: CGContext) {
    guard !run.glyphs.isEmpty else { return }
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: 0, y: y)
    context.scaleBy(x: 1, y: -1)
    context.textMatrix = .identity
    context.setFillColor(color)
    CTFontDrawGlyphs(font, run.glyphs, run.positions, run.glyphs.count, context)
  }

  private static func glyphs(for text: String, in font: NSFont) -> [CGGlyph] {
    let characters = Array(text.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    // A character that the font lacks keeps glyph 0, the box that stands for it.
    CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
    return glyphs
  }
}

/// Glyphs on one baseline, each with its place.
struct HexGlyphRun {
  private(set) var glyphs: [CGGlyph] = []
  private(set) var positions: [CGPoint] = []

  /// Adds `glyph` with its left edge at `x`.
  mutating func add(_ glyph: CGGlyph, at x: CGFloat) {
    glyphs.append(glyph)
    positions.append(CGPoint(x: x, y: 0))
  }
}
