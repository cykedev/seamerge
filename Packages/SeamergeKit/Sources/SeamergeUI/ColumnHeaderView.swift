import MergeModel
import PaneKit
import SwiftUI

/// The header above a single column: both sides of the comparison in the order the column reads
/// them, the side whose lines come first, an arrow, then the other side, each with its badge,
/// its name and a quiet button for its details.
///
/// Where the column shows images, the header names the side in view, or both sides while the
/// divider shows, and in Toggle a segmented control at its end switches between A and B.
///
/// A click on a side opens its details as well.
struct ColumnHeaderView: View {
  /// The side whose lines come first in a changed block, then the other one.
  var headers: [SideHeader]
  var theme: Theme

  /// Which side shows its details, which Show Details asks for as well.
  let details: HeaderDetails

  /// The thickness of the line that shows that the column has the keyboard focus, or `nil`
  /// while it has not.
  var focusLineWidth: CGFloat?

  /// What the column shows of two images, or `nil` while it shows the lines of both sides.
  var images: ColumnImages?

  /// Whether the header offers the segmented control of the sides, as in Toggle.
  var offersSides = false

  /// Shows what the segmented control asks for of the images.
  var show: (ColumnImages) -> Void = { _ in }

  var body: some View {
    if let images {
      imagesHeader(images)
    } else {
      linesHeader
    }
  }

  /// The header of the lines of both sides.
  private var linesHeader: some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      sides(headers)
      Spacer(minLength: 0)
    }
    .lineLimit(1)
    .padding(.horizontal, WindowMetrics.headerInset)
    .frame(height: WindowMetrics.headerHeight)
    .focusLine(width: focusLineWidth)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(Self.spokenName(of: headers)))
  }

  /// The sides of `shown`, with an arrow between two.
  private func sides(_ shown: [SideHeader]) -> some View {
    ForEach(Array(shown.enumerated()), id: \.element.role) { index, header in
      if index > 0 {
        Image(systemName: "arrow.right")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      side(header)
    }
  }

  /// The header of the images `images`: the side or sides in view, and the control that
  /// switches between them.
  private func imagesHeader(_ images: ColumnImages) -> some View {
    let shown =
      switch images {
      case .side(let role): headers.filter { $0.role == role }
      case .divider: headers.sorted { $0.role == .a && $1.role != .a }
      }
    return HStack(spacing: WindowMetrics.headerSpacing) {
      sides(shown)
      Spacer(minLength: 0)
      if offersSides, headers.count == 2 {
        ColumnImagesControl(headers: headers, theme: theme, selection: images, show: show)
          .fixedSize()
      }
    }
    .lineLimit(1)
    .padding(.horizontal, WindowMetrics.headerInset)
    .frame(height: WindowMetrics.headerHeight)
    .focusLine(width: focusLineWidth)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(Self.spokenName(of: shown)))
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
