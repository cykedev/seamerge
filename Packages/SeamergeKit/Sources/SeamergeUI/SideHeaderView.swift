import MergeModel
import PaneKit
import SwiftUI
import TextBasics

/// The header above the pane of an input: the badge of the side, its real name and role, and a
/// quiet button for its details.
///
/// A click anywhere on the header opens the details as well; the button is there so that the
/// keyboard and VoiceOver reach them too.
struct SideHeaderView: View {
  let header: SideHeader
  let theme: Theme

  /// Whether the details show, which Show Details asks for as well.
  let details: HeaderDetails

  /// The thickness of the line that shows that the pane has the keyboard focus, or `nil` while
  /// it has not.
  var focusLineWidth: CGFloat?

  /// Takes the file of the side as the result of a merge of images.
  var choose: (Role) -> Void = { _ in }

  var body: some View {
    HStack(spacing: WindowMetrics.headerSpacing) {
      SideNamesView(header: header, theme: theme)
      Spacer(minLength: 0)
      if let choice = header.resultChoice {
        ResultChoiceButton(
          role: header.role, isChosen: choice == .taken,
          increasesContrast: theme.increasesContrast, choose: choose)
      }
      SideDetailsButton(header: header) { details.shownRole = header.role }
    }
    .lineLimit(1)
    .padding(.horizontal, WindowMetrics.headerInset)
    .frame(height: WindowMetrics.headerHeight)
    .contentShape(Rectangle())
    .onTapGesture { details.shownRole = header.role }
    .popover(isPresented: details.isShown(header.role), arrowEdge: .bottom) {
      SideDetailsView(header: header, theme: theme)
    }
    .focusLine(width: focusLineWidth)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(header.spokenName))
  }
}

/// What a header says about a side: its badge, its real name and role, or the role alone where
/// both sides share the name, whether its file has unsaved changes, and its line endings and
/// encoding where they differ from the other sides, or the size and format of its image or the
/// size of its file.
///
/// In a merge of images, the name goes first: the size and format of the image show whole, or
/// not at all where the name needs the room, so that no number is cut.
struct SideNamesView: View {
  let header: SideHeader
  let theme: Theme

  var body: some View {
    if header.resultChoice == nil {
      names(showingImageSummary: true)
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: WindowMetrics.headerSpacing) { names(showingImageSummary: true) }
        HStack(spacing: WindowMetrics.headerSpacing) { names(showingImageSummary: false) }
      }
    }
  }

  /// The parts of the header after one another, with the size and format of the image if
  /// `showingImageSummary`.
  @ViewBuilder
  private func names(showingImageSummary: Bool) -> some View {
    SideBadge(role: header.role, theme: theme)
    if let roleText = header.roleText, header.rolePlacement == .beforeName {
      Text(roleText)
        .font(.subheadline)
        .layoutPriority(1)
    }
    if let help = header.headlineHelp {
      headline.help(Text(verbatim: help))
    } else {
      headline
    }
    if let roleText = header.roleText, header.rolePlacement == .afterName {
      Text(roleText)
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    if header.isEdited {
      Text(SideHeader.editedText)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .layoutPriority(1)
        .help(
          Text(
            "Save to write the copied changes to the file", bundle: .module,
            comment: "Help tag of Edited in the header of a file with unsaved changes."))
    }
    if let lineEndingStyle = header.differingLineEndingStyle {
      Text(lineEndingStyle.name)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .help(
          Text(
            "Differs from the line endings of the other files",
            bundle: .module,
            comment: "Help tag of the line endings in a header, shown only where they differ."))
    }
    if let encoding = header.differingEncoding {
      Text(encoding.name)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .help(
          Text(
            "Differs from the encoding of the other files", bundle: .module,
            comment: "Help tag of the encoding in a header, shown only where it differs."))
    }
    if let sizeSummary = header.sizeSummary {
      Text(sizeSummary)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .layoutPriority(1)
    }
    if showingImageSummary, let imageSummary = header.imageSummary {
      Text(imageSummary)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .layoutPriority(1)
    }
  }

  private var headline: some View {
    Text(header.headline)
      .font(.headline)
      .truncationMode(.middle)
  }
}

/// The quiet button ⓘ of a header, which opens the details of its side, so that the keyboard and
/// VoiceOver reach them too.
struct SideDetailsButton: View {
  let header: SideHeader
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "info.circle")
        .frame(width: WindowMetrics.minimumHitTarget, height: WindowMetrics.minimumHitTarget)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .foregroundStyle(.secondary)
    .help(Text("Show where this side comes from", bundle: .module, comment: "Help tag of ⓘ."))
    .accessibilityLabel(
      Text(
        "Details about \(header.spokenName)", bundle: .module,
        comment: "VoiceOver: the ⓘ of a header, such as Details about A, main."
      ))
  }
}

/// The letter of a side in a badge of its color, the color that a chosen toggle of the side
/// has: a clear yellow with a dark letter for the base.
struct SideBadge: View {
  let role: Role
  let theme: Theme

  var body: some View {
    Text(role.letter)
      .font(.caption.weight(.semibold))
      .foregroundStyle(Color(nsColor: theme.chosenSignColor(for: role.colorRole)))
      .padding(.horizontal, WindowMetrics.badgePadding)
      .frame(minWidth: WindowMetrics.badgeHeight, minHeight: WindowMetrics.badgeHeight)
      .background(Capsule().fill(Color(nsColor: theme.chosenFill(for: role.colorRole))))
      .fixedSize()
      .accessibilityHidden(true)
  }
}

/// The button in the header of a side of a merge of images that takes its image as the result:
/// Use A, and once it is taken, Using A with a check mark in the accent color, as a button that
/// is on; the buttons of the sides act as a group of radio buttons, of which one or
/// none is on, and clicking the one that is on leaves it on.
///
/// With increased contrast, the title and the check mark of the chosen side are bold.
struct ResultChoiceButton: View {
  let role: Role
  let isChosen: Bool
  let increasesContrast: Bool
  let choose: (Role) -> Void

  var body: some View {
    if isChosen {
      // The accent color of the system as a color of its own, which a window behind others
      // keeps, unlike the accent of a control: on the bezel as the tint of a button that is on,
      // and on the check mark; the title stays in the color of text, for its contrast.
      button {
        Label {
          Text(Self.chosenTitle(of: role)).fontWeight(weight)
        } icon: {
          Image(systemName: "checkmark")
            .fontWeight(weight)
            .foregroundStyle(Color(nsColor: .controlAccentColor))
        }
      }
      .tint(Color(nsColor: .controlAccentColor))
      .accessibilityAddTraits(.isSelected)
    } else {
      button { Text(SessionCommand.use(role).title) }
    }
  }

  /// The weight of the title and the check mark of the chosen side.
  private var weight: Font.Weight {
    increasesContrast ? .bold : .semibold
  }

  /// The button with `label`, which takes the side.
  private func button(@ViewBuilder label: () -> some View) -> some View {
    Button {
      choose(role)
    } label: {
      label()
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
    .fixedSize()
    .layoutPriority(2)
    .help(
      Text(
        "Take this image as the result of the merge", bundle: .module,
        comment: "Help tag of the button Use A in the header of an image of a merge."))
  }

  /// What the button of the chosen side says, such as Using A.
  static func chosenTitle(of role: Role) -> String {
    String(
      localized: "Using \(role.letter)", bundle: .module,
      comment: "The image of a side that a merge of images takes as a whole, such as Using A.")
  }
}

extension LineEnding {
  /// The short name of the line ending, as editors show it.
  var name: String {
    switch self {
    case .lf: String(localized: "LF", bundle: .module, comment: "Line endings: line feed.")
    case .crlf:
      String(localized: "CRLF", bundle: .module, comment: "Line endings: CR LF.")
    case .cr: String(localized: "CR", bundle: .module, comment: "Line endings: carriage return.")
    }
  }
}

extension LineEndingStyle {
  /// The short name of the line endings, as editors show it.
  var name: String {
    switch self {
    case .uniform(let lineEnding): lineEnding.name
    case .mixed:
      String(localized: "Mixed", bundle: .module, comment: "Line endings: more than one kind.")
    }
  }
}

extension FileEncoding {
  /// The name of the encoding, as editors show it.
  var name: String {
    switch self {
    case .utf8: String(localized: "UTF-8", bundle: .module, comment: "Encoding.")
    case .utf16LittleEndian:
      String(localized: "UTF-16 LE", bundle: .module, comment: "Encoding: UTF-16 little-endian.")
    case .utf16BigEndian:
      String(localized: "UTF-16 BE", bundle: .module, comment: "Encoding: UTF-16 big-endian.")
    case .utf32LittleEndian:
      String(localized: "UTF-32 LE", bundle: .module, comment: "Encoding: UTF-32 little-endian.")
    case .utf32BigEndian:
      String(localized: "UTF-32 BE", bundle: .module, comment: "Encoding: UTF-32 big-endian.")
    case .windows1252:
      String(localized: "Windows 1252", bundle: .module, comment: "Encoding: Windows code page.")
    case .isoLatin1:
      String(localized: "ISO 8859-1", bundle: .module, comment: "Encoding: ISO Latin 1.")
    case .macRoman: String(localized: "Mac Roman", bundle: .module, comment: "Encoding.")
    }
  }
}
