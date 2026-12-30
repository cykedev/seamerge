import AppKit

/// The line above the bytes that says why the files show so or may have more changes than were made,
/// with a button that shows their text where they have some.
@MainActor
final class HexNoteView: NSView {
  private let line = NSBox()

  /// Creates the line that says `note`, in two lines where the window is narrow.
  init(_ note: HexNote) {
    super.init(frame: .zero)
    let field = NSTextField(wrappingLabelWithString: note.text)
    field.font = .preferredFont(forTextStyle: .subheadline)
    field.isSelectable = false
    field.translatesAutoresizingMaskIntoConstraints = false
    line.boxType = .separator
    line.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    addSubview(line)
    let button = note.offersText ? Self.textButton() : nil
    if let button {
      addSubview(button)
    }
    // The button is higher than a line of text, which may take two lines without one.
    let tallest = button ?? field
    var constraints = [
      tallest.topAnchor.constraint(equalTo: topAnchor, constant: WindowMetrics.hexNoteInset),
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: WindowMetrics.headerInset),
      line.topAnchor.constraint(
        equalTo: tallest.bottomAnchor, constant: WindowMetrics.hexNoteInset),
      line.leadingAnchor.constraint(equalTo: leadingAnchor),
      line.trailingAnchor.constraint(equalTo: trailingAnchor),
      line.bottomAnchor.constraint(equalTo: bottomAnchor),
    ]
    if let button {
      constraints += [
        field.firstBaselineAnchor.constraint(equalTo: button.firstBaselineAnchor),
        button.leadingAnchor.constraint(
          equalTo: field.trailingAnchor, constant: WindowMetrics.headerInset),
        button.trailingAnchor.constraint(
          lessThanOrEqualTo: trailingAnchor, constant: -WindowMetrics.headerInset),
      ]
    } else {
      constraints.append(
        field.trailingAnchor.constraint(
          equalTo: trailingAnchor, constant: -WindowMetrics.headerInset))
    }
    NSLayoutConstraint.activate(constraints)
  }

  /// The button that shows the text of the files, which sends the command of the View menu.
  private static func textButton() -> NSButton {
    let button = NSButton(
      title: String(
        localized: "Show as Text", bundle: .module,
        comment: "Button after “This file is UTF-8 text with 1 NUL byte.”: show its lines."),
      target: nil, action: SessionCommand.showAsText.action)
    button.controlSize = .small
    button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
    button.toolTip = SessionCommand.showAsText.help
    button.translatesAutoresizingMaskIntoConstraints = false
    button.setContentCompressionResistancePriority(.required, for: .horizontal)
    return button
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
