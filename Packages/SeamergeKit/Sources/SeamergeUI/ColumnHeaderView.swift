import MergeModel
import PaneKit
import SwiftUI

/// The header above a single column: both sides of the comparison in the order the column reads
/// them, the side whose lines come first, an arrow, then the other side, each with its badge,
/// its name and a quiet button for its details.
///
/// Where the column shows the image of one side, the header names that side, as the header of
/// its pane does, and quietly at its end the side that Space shows instead.
///
/// A click on a side opens its details as well.
struct ColumnHeaderView: View {
  /// The side whose lines come first in a changed block, then the other one.
  let headers: [SideHeader]
  let theme: Theme

  /// Which side shows its details, which Show Details asks for as well.
  let details: HeaderDetails

  /// The thickness of the line that shows that the column has the keyboard focus, or `nil`
  /// while it has not.
  var focusLineWidth: CGFloat?

  /// The side whose image the column shows, or `nil` while it shows the lines of both.
  var shownRole: Role?

  var body: some View {
    if let shownRole, let shown = headers.first(where: { $0.role == shownRole }) {
      imageHeader(shown: shown, other: headers.first { $0.role != shownRole })
    } else {
      linesHeader
    }
  }

  /// The header of the lines of both sides.
  private var linesHeader: some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      ForEach(Array(headers.enumerated()), id: \.element.role) { index, header in
        if index > 0 {
          Image(systemName: "arrow.right")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        side(header)
      }
      Spacer(minLength: 0)
    }
    .lineLimit(1)
    .padding(.horizontal, WindowMetrics.headerInset)
    .frame(height: WindowMetrics.headerHeight)
    .focusLine(width: focusLineWidth)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(Self.spokenName(of: headers)))
  }

  /// The header of the image of `shown`, and of the side `other` that Space shows instead.
  private func imageHeader(shown: SideHeader, other: SideHeader?) -> some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      side(shown)
      Spacer(minLength: 0)
      if let other {
        OtherSideHint(other: other, theme: theme)
      }
    }
    .lineLimit(1)
    .padding(.horizontal, WindowMetrics.headerInset)
    .frame(height: WindowMetrics.headerHeight)
    .focusLine(width: focusLineWidth)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(shown.spokenName))
  }

  /// The names and the button ⓘ of the side of `header`, with the popover of its details.
  private func side(_ header: SideHeader) -> some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      SideNamesView(header: header, theme: theme)
      SideDetailsButton(header: header) { details.shownRole = header.role }
    }
    .contentShape(Rectangle())
    .onTapGesture { details.shownRole = header.role }
    .popover(isPresented: details.isShown(header.role), arrowEdge: .bottom) {
      SideDetailsView(header: header, theme: theme)
    }
  }

  /// What VoiceOver calls the header and the column below it: the sides of `headers` in the
  /// order of the column.
  static func spokenName(of headers: [SideHeader]) -> String {
    guard headers.count == 2 else { return headers.first?.spokenName ?? "" }
    return String(
      localized: "\(headers[0].spokenName) to \(headers[1].spokenName)", bundle: .module,
      comment:
        "VoiceOver: the header of a single column that shows both files, such as A, old.swift to B, new.swift."
    )
  }
}

/// The quiet end of the header of a single column of images: the side that Space shows instead
/// of the one in view, with its badge at full strength, so that the badge keeps its contrast.
struct OtherSideHint: View {
  /// The side that Space shows.
  let other: SideHeader
  let theme: Theme

  var body: some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      Text(
        "Space shows", bundle: .module,
        comment: "Header of a single column of images: the key that shows the other side.")
      SideBadge(role: other.role, theme: theme)
      Text(other.headline)
        .truncationMode(.middle)
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(
        "Space shows \(other.spokenName)", bundle: .module,
        comment:
          "VoiceOver: the end of the header of a single column of images, such as Space shows A, old.png."
      ))
  }
}
