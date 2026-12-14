package import AppKit

extension Theme {
  /// The fill of the field that says what happened to a file in a list: the symbol value of the
  /// side that has the file alone, a deleted file in the color of the earlier side and a new
  /// one in that of the later side, as in the panes; `nil` gives a gray for the other files.
  ///
  /// The letter on it takes ``filledLabelColor``.
  package func fileStatusFill(for role: ColorRole?) -> NSColor {
    guard let role else {
      return color { appearance, nsAppearance in
        NSColor.labelColor.resolved(in: nsAppearance)
          .withAlphaComponent(Palette.fileStatusFieldOpacity[appearance])
      }
    }
    return symbolColor(for: role)
  }

  /// The fill of that field in a row that is selected in a list with focus, which stands out
  /// from the accent color as the text of the row does.
  package static var emphasizedFileStatusFill: NSColor { .alternateSelectedControlTextColor }

  /// The letter on ``emphasizedFileStatusFill``, in the color of `role` or a gray for `nil`.
  ///
  /// The field is light in every appearance, so the letter takes the values made for a light
  /// ground also in dark appearances, where the symbol values are too pale for it.
  package func emphasizedFileStatusLetterColor(for role: ColorRole?) -> NSColor {
    color { appearance, _ in
      let lightAppearance: PaletteAppearance =
        switch appearance {
        case .light, .dark: .light
        case .lightHighContrast, .darkHighContrast: .lightHighContrast
        }
      guard let role else {
        let aqua = NSAppearance(
          named: lightAppearance == .light ? .aqua : .accessibilityHighContrastAqua)
        return (aqua.map { NSColor.labelColor.resolved(in: $0) } ?? .black)
          .withAlphaComponent(Palette.fileStatusFieldOpacity[lightAppearance])
      }
      return NSColor(rgb: Palette.symbol(of: role)[lightAppearance])
    }
  }
}
