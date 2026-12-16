/// How a window shows two images, one way at a time, which the toolbar and the View menu choose:
/// both as they are, the changed pixels highlighted, the two across a divider, or one at a time.
///
/// Every view steps through the changes of the images with the commands of the Go menu; Side by
/// Side lights the change only right after a jump to it, the others keep it lit.
enum ImageView: CaseIterable, Hashable {
  /// Both images side by side as they are, without marks.
  case sideBySide

  /// The changed pixels under a translucent overlay, which the tolerance thins out.
  case highlight

  /// Both images in one place across a divider, A on its left and B on its right.
  case swipe

  /// One image at a time in one place, the other one a click or Space away.
  case toggle

  /// The command that shows the images this way.
  var command: SessionCommand {
    switch self {
    case .sideBySide: .showSideBySide
    case .highlight: .showHighlight
    case .swipe: .showSwipe
    case .toggle: .showToggle
    }
  }

  /// The view that `command` shows, if it shows one.
  init?(command: SessionCommand) {
    guard let view = Self.allCases.first(where: { $0.command == command }) else { return nil }
    self = view
  }

  /// The views a window of a merge or a comparison offers: a merge, whose three images show side
  /// by side, none in one place, as it offers no arrangement of text in a single column.
  static func choices(inMerge isMerge: Bool) -> [ImageView] {
    isMerge ? [.sideBySide, .highlight] : allCases
  }

  /// The symbol of the view in the toolbar.
  var symbolName: String {
    switch self {
    case .sideBySide: "rectangle.split.2x1"
    case .highlight: "square.dashed.inset.filled"
    case .swipe: "slider.horizontal.below.rectangle"
    case .toggle: "arrow.left.arrow.right.square"
    }
  }

  /// Whether the view shows the images in one place, in the single column.
  var usesSingleColumn: Bool {
    self == .swipe || self == .toggle
  }
}
