/// What a session window shows of the lines of its files.
///
/// The window takes the commands of the lines only while it shows them and brings back no earlier
/// comparison; otherwise it takes those of a window of several files and of the footer, and
/// while it shows images or bytes those that act on them.
enum SessionPhase {
  /// The headers of the files above empty panes, while the task gets the lines ready; without
  /// one, before the window begins to wait for the lines of a file of its collection.
  case loading(Task<Void, Never>?)

  /// Why the files cannot be compared, in place of their lines.
  case unavailable(UnavailableComparison)

  /// Why a window of several files shows none of them, in place of the lines.
  case placeholder(CollectionPlaceholder)

  /// The images of the files, in place of their lines.
  case images(ImagePanes)

  /// The bytes of the files, in place of their lines.
  case hex(HexPanes)

  /// The lines of the files.
  case ready

  /// The task that gets the lines ready while the window waits for them, or `nil`.
  var filling: Task<Void, Never>? {
    if case .loading(let filling?) = self { filling } else { nil }
  }

  /// The comparison whose files cannot be compared, or `nil`.
  var unavailable: UnavailableComparison? {
    if case .unavailable(let comparison) = self { comparison } else { nil }
  }

  /// What the window says while it shows no file of its collection, or `nil`.
  var placeholder: CollectionPlaceholder? {
    if case .placeholder(let placeholder) = self { placeholder } else { nil }
  }

  /// The images the window shows in place of the lines, or `nil`.
  var images: ImagePanes? {
    if case .images(let images) = self { images } else { nil }
  }

  /// The bytes the window shows in place of the lines, or `nil`.
  var hex: HexPanes? {
    if case .hex(let hex) = self { hex } else { nil }
  }

  /// Whether the window holds the lines of its files, which it shows, or whose bytes or drawing it
  /// shows in their place.
  var holdsLines: Bool {
    switch self {
    case .ready: true
    case .hex(let hex): hex.sides.holdsLines
    case .images(let images): images.sides.areDrawings
    case .loading, .unavailable, .placeholder: false
    }
  }

  /// Whether the window shows lines, or will once they are ready, rather than images, bytes or why
  /// it shows none.
  var showsLines: Bool {
    switch self {
    case .loading, .ready: true
    case .unavailable, .placeholder, .images, .hex: false
    }
  }
}
