import MergeModel
import PaneKit
import SwiftUI

/// The header above a single column: both sides of the comparison in the order the column reads
/// them, the side whose lines come first, an arrow, then the other side, each with its badge,
/// its name and a quiet button for its details.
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

  var body: some View {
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
