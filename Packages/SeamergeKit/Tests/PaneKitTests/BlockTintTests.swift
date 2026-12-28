import AppKit
import Testing

@testable import PaneKit

/// Checks how strongly the rows of a block are tinted in every look: the current block more
/// strongly than every other one, and a changed run within a line at the full strength of its
/// block.
@MainActor
@Suite struct BlockTintTests {
  /// The full opacity of the tint of a row of A in each look, from which the other blocks and the
  /// current block are measured, in the order of ``Look/all``.
  private static let fullRowOpacity: [CGFloat] = [0.18, 0.24, 0.24, 0.26]

  /// How much stronger the current block is tinted in the color of a side, in the same order.
  private static let currentFactor: [CGFloat] = [1.5, 1.2, 1.5, 1.35]

  /// How much stronger the current block is tinted in the color of the base, in the same order.
  private static let currentBaseFactor: [CGFloat] = [1.5, 1.2, 1.5, 1.2]

  /// How much stronger the current block is tinted in red or a neutral tone, in every look.
  private static let currentFaintFactor: CGFloat = 1.5

  /// The opacity that a changed run within a line adds up to with its row, in the same order.
  private static let runOpacity: [CGFloat] = [0.36, 0.40, 0.44, 0.42]

  /// The opacity that a changed run within a line of the current block adds up to with its row,
  /// in the same order.
  private static let currentRunOpacity: [CGFloat] = [0.50, 0.52, 0.62, 0.60]

  private static let tintedStyles: [BlockStyle] = [
    .tinted(.a), .tinted(.b), .tinted(.conflict), .original, .combined, .handwritten,
  ]

  @Test(arguments: Look.all.indices)
  func otherBlocksTakeSevenTenthsOfTheirTintAndTheCurrentBlockTakesMore(look index: Int) throws {
    let look = Look.all[index]
    let theme = Theme(increasesContrast: look.increasesContrast)
    let full = Self.fullRowOpacity[index]
    let other = try opacity(
      theme.rowFill(for: .tinted(.a), isFiller: false, isCurrent: false), look)
    let current = try opacity(
      theme.rowFill(for: .tinted(.a), isFiller: false, isCurrent: true), look)
    #expect(abs(other - full * 0.7) < 0.002, "\(look.name): \(other)")
    #expect(abs(current - full * Self.currentFactor[index]) < 0.002, "\(look.name): \(current)")
    // Every tint keeps its steps between current, other and filler.
    for style in Self.tintedStyles {
      let current = try opacity(theme.rowFill(for: style, isFiller: false, isCurrent: true), look)
      let other = try opacity(theme.rowFill(for: style, isFiller: false, isCurrent: false), look)
      let filler = try opacity(theme.rowFill(for: style, isFiller: true, isCurrent: false), look)
      let factor =
        switch style {
        case .tinted(.conflict), .handwritten: Self.currentFaintFactor
        case .original: Self.currentBaseFactor[index]
        default: Self.currentFactor[index]
        }
      #expect(abs(other / current - 0.7 / factor) < 0.01, "\(look.name) \(style)")
      #expect(abs(filler / other - 0.5) < 0.01, "\(look.name) \(style)")
    }
  }

  @Test(arguments: Look.all.indices)
  func changedRunsReachTheFullStrengthOfTheirBlock(look index: Int) throws {
    let look = Look.all[index]
    let theme = Theme(increasesContrast: look.increasesContrast)
    for style in [BlockStyle.tinted(.a), .tinted(.b), .combined] {
      for isCurrent in [false, true] {
        let row = try opacity(
          theme.rowFill(for: style, isFiller: false, isCurrent: isCurrent), look)
        let run = try opacity(theme.runFill(for: style, isCurrent: isCurrent), look)
        let total = 1 - (1 - row) * (1 - run)
        let expected = (isCurrent ? Self.currentRunOpacity : Self.runOpacity)[index]
        #expect(
          abs(total - expected) < 0.002,
          "\(look.name) \(style)\(isCurrent ? ", current" : ""): \(total)")
      }
    }
  }

  /// The hairlines at the edges of a block keep their strength beside the quieter rows, so that
  /// the block still reads as a band, also against the stronger rows of the current block.
  @Test(arguments: Look.all.indices)
  func hairlinesKeepTheirStrength(look index: Int) throws {
    let look = Look.all[index]
    let theme = Theme(increasesContrast: look.increasesContrast)
    let resolve = { (color: NSColor?) in Contrast.resolve(color, in: look.appearance) }
    let ground = Contrast.over(resolve(.textBackgroundColor), .white)
    let edge = try #require(
      resolve(theme.edgeColor(between: .tinted(.a), and: nil, isOnlyBoundary: false)))
    let symbol = try #require(resolve(theme.symbolColor(for: .a)))
    let isDark = look.appearanceName == .darkAqua
    let surface = NSColor(rgb: isDark ? 0x5AA6FF : 0x1464D2)
    let edgeFactor: CGFloat = isDark ? 3.0 : 3.2
    let expected = Contrast.over(
      surface.withAlphaComponent(Self.fullRowOpacity[index] * edgeFactor), ground)
    #expect(difference(edge, expected) < 0.01, "\(look.name): \(edge) instead of \(expected)")
    #expect(difference(edge, symbol) > 0.05)
  }

  private func opacity(_ color: NSColor?, _ look: Look) throws -> CGFloat {
    try #require(Contrast.resolve(color, in: look.appearance)).alphaComponent
  }

  private func difference(_ first: NSColor, _ second: NSColor) -> CGFloat {
    max(
      abs(first.redComponent - second.redComponent),
      abs(first.greenComponent - second.greenComponent),
      abs(first.blueComponent - second.blueComponent))
  }
}
