import AppKit
import FolderCompare
import PaneKit

/// A row of the file list: the icon of the kind of file, its name, a dot while it has copied
/// changes that are not saved, and at the end a field with a letter that says what happened to
/// the file.
@MainActor
final class FileListCell: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("FileListCell")

  /// The icon of the kind of file, as the system shows it.
  let icon = NSImageView()

  /// The name of the file, shortened in its middle where the row is too narrow for it.
  let name = NSTextField(labelWithString: "")

  /// The dot of a file with copied changes that are not saved.
  let changedDot = NSImageView()

  /// The field that says what happened to the file.
  let statusField = FileStatusField()

  /// Where the dot stands while it shows.
  private var dotConstraints: [NSLayoutConstraint] = []

  init() {
    super.init(frame: .zero)
    identifier = Self.identifier
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.setAccessibilityElement(false)
    name.lineBreakMode = .byTruncatingMiddle
    name.font = .preferredFont(forTextStyle: .body)
    name.textColor = .labelColor
    name.setAccessibilityElement(false)
    name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    // The dot of a document with unsaved changes, as in the close button: a template image that
    // takes the color of the text, also in a selected row.
    changedDot.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
      .withSymbolConfiguration(
        NSImage.SymbolConfiguration(pointSize: WindowMetrics.changedFileDotSize, weight: .regular))
    changedDot.setAccessibilityElement(false)
    for view in [icon, name, changedDot, statusField] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    imageView = icon
    textField = name
    let spacing = WindowMetrics.fileRowSpacing
    dotConstraints = [
      name.trailingAnchor.constraint(
        lessThanOrEqualTo: changedDot.leadingAnchor, constant: -spacing)
    ]
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: WindowMetrics.fileRowInset),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: WindowMetrics.fileIconSize),
      icon.heightAnchor.constraint(equalToConstant: WindowMetrics.fileIconSize),
      name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: spacing),
      name.trailingAnchor.constraint(
        lessThanOrEqualTo: statusField.leadingAnchor, constant: -spacing),
      name.centerYAnchor.constraint(equalTo: centerYAnchor),
      changedDot.trailingAnchor.constraint(
        equalTo: statusField.leadingAnchor, constant: -spacing),
      changedDot.centerYAnchor.constraint(equalTo: centerYAnchor),
      changedDot.widthAnchor.constraint(equalToConstant: WindowMetrics.changedFileDotSize),
      changedDot.heightAnchor.constraint(equalToConstant: WindowMetrics.changedFileDotSize),
      statusField.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -WindowMetrics.fileRowEndInset),
      statusField.centerYAnchor.constraint(equalTo: centerYAnchor),
      statusField.widthAnchor.constraint(equalToConstant: WindowMetrics.fileStatusFieldWidth),
      statusField.heightAnchor.constraint(equalToConstant: WindowMetrics.fileStatusFieldHeight),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.cell)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { statusField.isEmphasized = backgroundStyle == .emphasized }
  }

  /// Shows `file` with `icon`, the field of what happened to it in the colors of `theme`, and a
  /// dot if it `isChanged`; VoiceOver reads its name, its folder, what happened, with the path a
  /// renamed file had, and Edited.
  func show(_ file: CollectedFile, icon: NSImage, isChanged: Bool, theme: Theme) {
    let path = file.path as NSString
    self.icon.image = icon
    name.stringValue = path.lastPathComponent
    changedDot.isHidden = !isChanged
    // A hidden dot takes no room from the name.
    if isChanged {
      NSLayoutConstraint.activate(dotConstraints)
    } else {
      NSLayoutConstraint.deactivate(dotConstraints)
    }
    let presentation = file.change.presentation
    statusField.show(presentation, theme: theme)
    toolTip = presentation.toolTip(for: file.path)
    setAccessibilityLabel(
      [
        path.lastPathComponent, path.deletingLastPathComponent, presentation.state,
        isChanged ? SideHeader.editedText : "",
      ]
      .filter { !$0.isEmpty }.joined(separator: ", "))
  }
}

/// The heading of a folder in the file list: the folder relative to the top, quiet and
/// semibold, shortened in its middle, whose help tag shows it whole.
@MainActor
final class FolderHeadingCell: NSTableCellView {
  static let identifier = NSUserInterfaceItemIdentifier("FolderHeadingCell")

  /// The name of the folder.
  ///
  /// It is not the ``textField`` of the cell: the table blends that of a heading into the
  /// sidebar, whatever its color, down to a contrast of 1.6 : 1 in the light appearance and
  /// 3.1 : 1 in the dark one.
  let label = NSTextField(labelWithString: "")

  init() {
    super.init(frame: .zero)
    identifier = Self.identifier
    label.font = .systemFont(
      ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold)
    // Folders of a project often differ near the start (src/main against src/test) and are named
    // by their end; the middle is what they share.
    label.lineBreakMode = .byTruncatingMiddle
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.setAccessibilityElement(false)
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: WindowMetrics.fileRowInset),
      label.trailingAnchor.constraint(
        lessThanOrEqualTo: trailingAnchor, constant: -WindowMetrics.fileRowEndInset),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.cell)
  }

  required init?(coder: NSCoder) {
    nil
  }

  /// Shows `folder` in `color`.
  func show(_ folder: String, color: NSColor) {
    label.stringValue = folder
    label.textColor = color
    toolTip = folder
    setAccessibilityLabel(
      String(
        localized: "Folder, \(folder)", bundle: .module,
        comment:
          "VoiceOver: the heading of a folder in the list of files, such as Folder, Sources/Orders."
      ))
  }
}

/// The row of the heading of a folder, which has the window background beneath it while rows
/// scroll beneath it at the top of the list, so that they do not show through it; otherwise it
/// lets the sidebar show through as every row does.
@MainActor
final class FolderHeadingRowView: NSTableRowView {
  static let identifier = NSUserInterfaceItemIdentifier("FolderHeadingRowView")

  /// The list of the row, in whose view a row that stays at the top does not lie.
  weak var table: NSTableView?

  /// Whether the row was drawn on the window background last.
  private var hasBackground = false

  init() {
    super.init(frame: .zero)
    identifier = Self.identifier
  }

  required init?(coder: NSCoder) {
    nil
  }

  /// Draws the row again if rows began or stopped to scroll beneath it since it was drawn.
  func listDidScroll() {
    if liesOverRows != hasBackground {
      needsDisplay = true
    }
  }

  /// Whether another row lies beneath this one, which stays at the top of the list.
  ///
  /// A heading that begins the list counts as staying at the top even before the list scrolls,
  /// when nothing lies beneath it yet.
  var liesOverRows: Bool {
    guard isFloating, let table, let scrollView = table.enclosingScrollView else { return false }
    let next = table.row(for: self) + 1
    guard next > 0, next < table.numberOfRows else { return false }
    let top = scrollView.contentView.bounds.minY + scrollView.contentInsets.top
    return top + bounds.height > table.rect(ofRow: next).minY
  }

  override func drawBackground(in dirtyRect: NSRect) {
    hasBackground = liesOverRows
    guard hasBackground else { return }
    NSColor.windowBackgroundColor.setFill()
    dirtyRect.fill()
  }
}
