import AppKit

/// The line above the bytes that says why a comparison may show more changes than were made.
@MainActor
final class HexNoteView: NSView {
  private let line = NSBox()

  /// Creates the line that says `text`, in two lines where the window is narrow.
  init(text: String) {
    super.init(frame: .zero)
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .preferredFont(forTextStyle: .subheadline)
    field.isSelectable = false
    field.translatesAutoresizingMaskIntoConstraints = false
    line.boxType = .separator
    line.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    addSubview(line)
    NSLayoutConstraint.activate([
      field.topAnchor.constraint(equalTo: topAnchor, constant: WindowMetrics.hexNoteInset),
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: WindowMetrics.headerInset),
      field.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -WindowMetrics.headerInset),
      line.topAnchor.constraint(equalTo: field.bottomAnchor, constant: WindowMetrics.hexNoteInset),
      line.leadingAnchor.constraint(equalTo: leadingAnchor),
      line.trailingAnchor.constraint(equalTo: trailingAnchor),
      line.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
  }
}
