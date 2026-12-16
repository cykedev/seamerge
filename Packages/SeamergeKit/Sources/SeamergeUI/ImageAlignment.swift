import CoreGraphics

/// How images of different sizes line up while they show together, coupled side by side or in
/// one place: at their top-left corners, as a window that grew keeps its content, or at their
/// centers, as an icon drawn anew at another size does.
///
/// The images share a frame as wide as the widest and as tall as the tallest of them; each lies
/// in it as the alignment says, and the panes scroll and zoom the frame together.
enum ImageAlignment: CaseIterable, Hashable {
  /// The top-left corners of the images on one point, as images open.
  case topLeft

  /// The centers of the images on one point.
  case center

  /// The command that aligns the images this way.
  var command: SessionCommand {
    switch self {
    case .topLeft: .alignTopLeftCorners
    case .center: .alignCenters
    }
  }

  /// The alignment that `command` chooses, if it chooses one.
  init?(command: SessionCommand) {
    guard let alignment = Self.allCases.first(where: { $0.command == command }) else {
      return nil
    }
    self = alignment
  }

  /// The symbol of the alignment in the footer.
  var symbolName: String {
    switch self {
    case .topLeft: "rectangle.inset.topleft.filled"
    case .center: "rectangle.center.inset.filled"
    }
  }

  /// Where an image of `size` pixels lies in a frame of `frame` pixels, from the top-left corner
  /// of the frame, on whole pixels, so that its pixels stay on the pixels of the display at its
  /// actual size and above.
  func offset(of size: CGSize, in frame: CGSize) -> CGPoint {
    switch self {
    case .topLeft:
      .zero
    case .center:
      CGPoint(
        x: max(frame.width - size.width, 0) / 2, y: max(frame.height - size.height, 0) / 2
      ).rounded
    }
  }
}

extension CGPoint {
  /// The point on whole units, rounded down.
  fileprivate var rounded: CGPoint {
    CGPoint(x: x.rounded(.down), y: y.rounded(.down))
  }
}
