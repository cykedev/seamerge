import AppKit
import FolderCompare
import PaneKit

/// The small filled field at the end of a row of the file list that says with a letter what
/// happened to the file.
///
/// In a row selected in a list with focus the field turns light, as the text of the row does,
/// and the letter takes the color of the change. VoiceOver does not see the field: the row says
/// what happened in words.
@MainActor
final class FileStatusField: NSView {
  /// Whether the field stands in a row that is selected in a list with focus.
  var isEmphasized = false {
    didSet {
      if isEmphasized != oldValue { needsDisplay = true }
    }
  }

  private(set) var letter = ""
  private var colorRole: ColorRole?
  private var theme = Theme()

  override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(false)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: WindowMetrics.fileStatusFieldWidth, height: WindowMetrics.fileStatusFieldHeight)
  }

  /// Shows `presentation` in the colors of `theme`.
  func show(_ presentation: CollectedFile.Change.Presentation, theme: Theme) {
    letter = presentation.letter
    colorRole = presentation.colorRole
    self.theme = theme
    needsDisplay = true
  }

  /// The fill of the field as it stands.
  var fill: NSColor {
    isEmphasized ? Theme.emphasizedFileStatusFill : theme.fileStatusFill(for: colorRole)
  }

  /// The color of the letter as it stands.
  var letterColor: NSColor {
    isEmphasized
      ? theme.emphasizedFileStatusLetterColor(for: colorRole) : theme.filledLabelColor
  }

  override func draw(_ dirtyRect: NSRect) {
    let radius = WindowMetrics.fileStatusFieldCornerRadius
    fill.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    let text = NSAttributedString(
      string: letter,
      attributes: [.font: Self.font, .foregroundColor: letterColor])
    let size = text.size()
    text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
  }

  private static let font = NSFont.systemFont(
    ofSize: WindowMetrics.fileStatusLetterSize, weight: .bold)
}
