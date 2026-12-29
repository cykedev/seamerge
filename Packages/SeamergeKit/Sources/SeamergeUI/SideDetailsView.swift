import GitSupport
import ImageCompare
import PaneKit
import SwiftUI

/// The details of a side in the popover of its header: the commit it comes from, its author and
/// date, where the file was read from, its encoding, and how its lines end, or the facts of its
/// image or its size.
struct SideDetailsView: View {
  let header: SideHeader
  let theme: Theme

  var body: some View {
    VStack(alignment: .leading, spacing: WindowMetrics.detailsSpacing) {
      HStack(spacing: WindowMetrics.headerSpacing) {
        SideBadge(role: header.role, theme: theme)
        Text(header.name).font(.headline)
        if let roleText = header.roleText {
          Text(roleText).font(.subheadline).foregroundStyle(.secondary)
        }
      }
      Grid(
        alignment: .leadingFirstTextBaseline, horizontalSpacing: WindowMetrics.headerSpacing,
        verticalSpacing: WindowMetrics.detailsRowSpacing
      ) {
        if let commit = header.details.commit {
          row(
            Text("Commit", bundle: .module, comment: "Details of a side: the commit."),
            value: "\(commit.abbreviatedHash) \(commit.subject)")
          row(
            Text(
              "Author", bundle: .module, comment: "Details of a side: the author of the commit."),
            value: commit.authorName)
          row(
            Text("Date", bundle: .module, comment: "Details of a side: when the commit was made."),
            value: commit.authorDate.formatted(date: .abbreviated, time: .shortened))
        }
        row(
          Text(
            "File", bundle: .module, comment: "Details of a side: where the file was read from."),
          value: header.details.location)
        if let exactSize = header.exactSize {
          row(
            Text(
              "File Size", bundle: .module, comment: "Details of a side: the length of its file."),
            value: exactSize)
        }
        if header.image == nil, header.byteCount == nil, let encoding = header.details.encoding {
          row(
            Text("Encoding", bundle: .module, comment: "Details of a side: UTF-8 and the like."),
            value: encoding.name)
        }
        if let image = header.image {
          imageRows(image)
        }
        if header.image == nil, let lineEndingStyle = header.details.lineEndingStyle {
          row(
            Text(
              "Line Endings", bundle: .module,
              comment:
                "Line endings: the label in the details of a side, LF, CRLF or CR, and the submenu of the File menu that chooses those of the result."
            ),
            value: lineEndingStyle.name)
        }
      }
    }
    .padding(WindowMetrics.detailsInset)
    .frame(maxWidth: WindowMetrics.detailsMaximumWidth, alignment: .leading)
  }

  /// The facts of the image of the side: its size, the length of its file, its color profile,
  /// depth and alpha, and which of several images shows.
  @ViewBuilder
  private func imageRows(_ image: ImageInfo) -> some View {
    row(
      Text("Size", bundle: .module, comment: "Details of an image: its width and height."),
      value: String(
        localized: "\(image.sizeText) pixels", bundle: .module,
        comment: "Details of an image: its width and height, such as 1024 × 768 pixels."))
    if let compositionText = image.compositionText {
      row(
        Text(
          "Contents", bundle: .module,
          comment: "Details of an image: the frames or images of the file, and which shows."),
        value: compositionText)
    }
    row(
      Text("File Size", bundle: .module, comment: "Details of a side: the length of its file."),
      value: image.fileSizeText)
    row(
      Text("Format", bundle: .module, comment: "Details of an image: its format."),
      value: image.formatDescription)
    row(
      Text("Color Profile", bundle: .module, comment: "Details of an image: its color profile."),
      value: image.colorProfile
        ?? String(
          localized: "None", bundle: .module, comment: "Details of an image: no color profile."))
    row(
      Text("Depth", bundle: .module, comment: "Details of an image: the depth of its colors."),
      value: image.depthText)
    row(
      Text("Alpha", bundle: .module, comment: "Details of an image: whether it has alpha."),
      value: image.alphaText)
  }

  private func row(_ label: Text, value: String) -> some View {
    GridRow {
      label.foregroundStyle(.secondary).gridColumnAlignment(.trailing)
      Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
  }
}
