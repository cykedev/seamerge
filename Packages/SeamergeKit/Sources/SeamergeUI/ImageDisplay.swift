/// How a session window compares and shows images, for every file of the window: SVG files as
/// text, as they open, or drawn as images once the user asks for it; the view of the images; the
/// spotlight on their changes; how images of different sizes line up; how far a pixel may move
/// before it counts as changed.
struct ImageDisplay {
  /// Whether the SVG files of the window show as images.
  var showsDrawingsAsImages = false

  /// How the window shows the images, as the environment of the window says as it opens: Swipe,
  /// or Side by Side where Swipe cannot show them, as in a merge.
  var view = ImageView.swipe

  /// Whether the images show the spotlight on their changes, as the window opens.
  var showsSpotlight = true

  /// How images of different sizes line up, at their top-left corners as the window opens.
  var alignment = ImageAlignment.topLeft

  /// How far the channels of a pixel may move before it counts as changed, from 0 to 1; exact as
  /// the window opens.
  var tolerance: Float = 0

  /// The drawing of the SVG file in view, while it is under way.
  var drawing: Task<Void, Never>?
}
