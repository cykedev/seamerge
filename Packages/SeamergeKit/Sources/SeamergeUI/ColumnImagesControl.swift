import AppKit
import MergeModel
import PaneKit
import SwiftUI

/// The segmented control in the header of a single column of images in Toggle: the badge of A and
/// the badge of B, of which the one the column shows is selected.
///
/// It is the system's control, with its keyboard and VoiceOver; each segment has a help tag and
/// a name for VoiceOver.
struct ColumnImagesControl: NSViewRepresentable {
  /// The headers of the sides, A among them and B.
  let headers: [SideHeader]
  let theme: Theme

  /// What the column shows.
  let selection: ColumnImages

  /// Shows what a click on a segment asks for.
  let show: (ColumnImages) -> Void

  /// The side whose image each segment shows, from left to right.
  static let segments: [Role] = [.a, .b]

  func makeNSView(context: Context) -> NSSegmentedControl {
    let control = NSSegmentedControl()
    control.segmentCount = Self.segments.count
    control.trackingMode = .selectOne
    control.controlSize = .small
    control.target = context.coordinator
    control.action = #selector(Coordinator.choose(_:))
    return control
  }

  func updateNSView(_ control: NSSegmentedControl, context: Context) {
    context.coordinator.show = show
    for (index, role) in Self.segments.enumerated() {
      let header = headers.first { $0.role == role }
      control.setImage(
        Self.badge(of: role, theme: theme, spokenName: header?.spokenName), forSegment: index)
      control.setToolTip(
        header.map { Self.help(showing: $0) } ?? SessionCommand.showOtherSide.help,
        forSegment: index)
      control.setWidth(Self.segmentWidth, forSegment: index)
    }
    control.selectedSegment =
      Self.segments.firstIndex { selection == .side($0) } ?? -1
    control.setAccessibilityLabel(
      String(
        localized: "Shown Image", bundle: .module,
        comment:
          "VoiceOver: the segmented control in the header of a single column of images: A, B."
      ))
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(show: show)
  }

  /// Receives the clicks of the control.
  @MainActor
  final class Coordinator: NSObject {
    var show: (ColumnImages) -> Void

    init(show: @escaping (ColumnImages) -> Void) {
      self.show = show
    }

    @objc func choose(_ sender: NSSegmentedControl) {
      guard ColumnImagesControl.segments.indices.contains(sender.selectedSegment) else { return }
      show(.side(ColumnImagesControl.segments[sender.selectedSegment]))
    }
  }

  /// The help tag of the segment that shows the image of the side of `header`, such as “Show
  /// Earlier Version”.
  static func help(showing header: SideHeader) -> String {
    String(
      localized: "Show \(header.headline)", bundle: .module,
      comment:
        "Help tag of a segment in the header of a single column of images, such as Show Earlier Version."
    )
  }

  /// The badge of the side of `role` as an image, drawn in the colors of the appearance in which
  /// the control draws it, named `spokenName` for VoiceOver.
  static func badge(of role: Role, theme: Theme, spokenName: String?) -> NSImage {
    let font = NSFont.systemFont(
      ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .semibold)
    let letter = NSAttributedString(
      string: role.letter,
      attributes: [.font: font, .foregroundColor: theme.chosenSignColor(for: role.colorRole)])
    let height = WindowMetrics.badgeHeight
    let size = CGSize(
      width: max(letter.size().width + 2 * WindowMetrics.badgePadding, height), height: height)
    let image = NSImage(size: size, flipped: false) { rect in
      theme.chosenFill(for: role.colorRole).setFill()
      NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
      let textSize = letter.size()
      letter.draw(
        at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
      return true
    }
    image.accessibilityDescription = spokenName
    return image
  }

  /// The width of each segment, the same for both.
  private static let segmentWidth: CGFloat = 32
}
