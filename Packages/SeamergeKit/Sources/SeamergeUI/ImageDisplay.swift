/// How a session window shows the SVG files among its files: as text, as they open, or drawn as
/// images, for every SVG file of the window once the user asks for it.
struct ImageDisplay {
  /// Whether the SVG files of the window show as images.
  var showsDrawingsAsImages = false

  /// The drawing of the SVG file in view, while it is under way.
  var drawing: Task<Void, Never>?
}
