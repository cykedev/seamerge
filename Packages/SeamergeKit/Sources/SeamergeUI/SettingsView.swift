import MergeModel
import SwiftUI

/// The form of the page General of Settings: how the code is drawn, which every window shows at
/// once, and how each new window starts.
struct SettingsView: View {
  @Bindable var settings: UserSettings

  /// The families of fonts of fixed width to choose from, besides the font of the system.
  let fontFamilies: [String]

  /// Whether the app checks for updates by itself, if it checks for updates at all.
  var updates: (any AutomaticUpdateSetting)?

  var body: some View {
    Form {
      textSection
      Section {
        Picker(selection: $settings.comparisonMode) {
          ForEach(SessionFooterView.modeCommands, id: \.self) { command in
            if let mode = command.comparisonMode {
              Text(command.title).tag(mode)
            }
          }
        } label: {
          Text(SessionCommand.comparisonModeLabel)
        }
        Toggle(SessionCommand.toggleSyntaxHighlighting.title, isOn: $settings.highlightsSyntax)
        Toggle(SessionCommand.toggleLineWrapping.title, isOn: $settings.wrapsLines)
        Picker(selection: $settings.alignsLines) {
          Text(LineArrangement.aligned.title).tag(true)
          Text(LineArrangement.connected.title).tag(false)
        } label: {
          Text(
            "Side by Side", bundle: .module,
            comment: "Settings: how a new window lays out the files side by side.")
        }
        Toggle(isOn: $settings.showsSingleColumn) {
          Text(LineArrangement.singleColumn.title)
          Text(
            "Comparisons of two files only; merges show the files side by side.", bundle: .module,
            comment: "Settings: which new windows start with a single column.")
        }
        Toggle(SessionCommand.toggleInvisibles.title, isOn: $settings.showsInvisibles)
        Toggle(isOn: $settings.showsBase) {
          Text(
            "Show Base", bundle: .module,
            comment: "View menu command, and the setting of whether a new merge shows the base.")
        }
      } header: {
        Text(Self.newWindowsHeading)
      } footer: {
        Text(
          "Each window starts like this. The switches in a window’s toolbar and footer change only that window.",
          bundle: .module, comment: "Settings: note below the group of how a new window starts.")
      }
      Section {
        Toggle(isOn: $settings.goesToNextChange) {
          Text(
            "Go to Next Change After Choosing", bundle: .module,
            comment:
              "Settings: whether Use A and the like go on to the next open conflict, and Copy to Right and the like to the next change."
          )
          Text(
            "After Use A, Use B and the like on an open conflict, and after Copy to Right or Copy to Left.",
            bundle: .module, comment: "Settings: when the window goes on to the next change.")
        }
      } header: {
        Text("Merging", bundle: .module, comment: "Settings: heading of the merge group.")
      }
      if let updateSelection {
        Section {
          Toggle(isOn: updateSelection) {
            Text(
              "Check for Updates Automatically", bundle: .module,
              comment: "Settings: whether the app asks once a day whether a new version exists.")
            // Plain text, so that the name of the server reads as a statement, not as a link.
            Text(
              String(
                localized:
                  "Seamerge asks www.seamerge.app once a day whether a new version exists.",
                bundle: .module, comment: "Settings: what checking for updates sends where."))
          }
        } header: {
          Text("Updates", bundle: .module, comment: "Settings: heading of the group of updates.")
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: WindowMetrics.settingsWidth)
    .fixedSize()
  }

  private var textSection: some View {
    Section {
      Picker(selection: $settings.fontFamily) {
        Text("SF Mono", bundle: .module, comment: "Settings: the monospaced font of the system.")
          .tag(String?.none)
        Divider()
        ForEach(fontFamilies, id: \.self) { family in
          Text(verbatim: family).tag(String?.some(family))
        }
      } label: {
        Text("Font", bundle: .module, comment: "Settings: the font of the code.")
      }
      Picker(selection: fontSizeSelection) {
        ForEach(Self.fontSizes, id: \.self) { size in
          Text(Self.sizeText(size)).tag(size)
        }
      } label: {
        Text("Size", bundle: .module, comment: "Settings: the size of the code.")
      }
      Picker(selection: $settings.lineSpacing) {
        ForEach(LineSpacing.allCases, id: \.self) { spacing in
          Text(spacing.title).tag(spacing)
        }
      } label: {
        Text("Line Spacing", bundle: .module, comment: "Settings: how far apart lines are.")
      }
      Picker(selection: tabWidthSelection) {
        ForEach(Self.tabWidths, id: \.self) { width in
          Text(Self.tabWidthText(width)).tag(width)
        }
      } label: {
        Text("Tab Width", bundle: .module, comment: "Settings: the width of a tab.")
      }
    } header: {
      Text("Text", bundle: .module, comment: "Settings: heading of the group of the code font.")
    } footer: {
      Text(Self.appliesAtOnceNote)
    }
  }

  /// The heading of a group of how a new window starts.
  static var newWindowsHeading: String {
    String(
      localized: "New Windows", bundle: .module,
      comment: "Settings: heading of the group of how a new window starts.")
  }

  /// The note below a group whose changes every open window shows at once.
  static var appliesAtOnceNote: String {
    String(
      localized: "Every window shows the change at once.", bundle: .module,
      comment: "Settings: note below a group whose changes every open window shows at once.")
  }

  /// The sizes of the code to choose from, in whole points.
  static let fontSizes = Array(
    Int(UserSettings.fontSizes.lowerBound)...Int(UserSettings.fontSizes.upperBound))

  /// The widths of a tab to choose from, in spaces.
  static let tabWidths = Array(UserSettings.tabWidths)

  /// The size chosen in the menu, in whole points, so that a size between two in the menu, which
  /// only the user defaults can hold, still selects the nearest.
  var fontSizeSelection: Binding<Int> {
    Binding(
      get: { Int(settings.fontSize.rounded()) },
      set: { settings.fontSize = CGFloat($0) })
  }

  /// The width of a tab chosen in the menu.
  var tabWidthSelection: Binding<Int> {
    $settings.tabWidth
  }

  /// Whether the app checks for updates by itself, as the switch shows and changes it; none if
  /// the app does not check for updates.
  var updateSelection: Binding<Bool>? {
    updates.map { updates in
      Binding(
        get: { updates.checksAutomatically },
        set: { updates.checksAutomatically = $0 })
    }
  }

  /// The name of a size in the menu, such as 13 pt.
  static func sizeText(_ size: Int) -> String {
    String(
      localized: "\(size) pt", bundle: .module,
      comment: "Settings: the size of the code, such as 13 pt.")
  }

  /// The name of a width of a tab in the menu, such as 4 spaces.
  static func tabWidthText(_ width: Int) -> String {
    String(
      localized: "\(width) spaces", bundle: .module,
      comment: "Settings: the width of a tab, such as 4 spaces.")
  }
}

extension LineSpacing {
  /// The name of the spacing in Settings.
  var title: String {
    switch self {
    case .compact:
      String(localized: "Compact", bundle: .module, comment: "Settings: lines close together.")
    case .standard:
      String(
        localized: "Standard", bundle: .module, comment: "Settings: lines at standard spacing.")
    case .spacious:
      String(localized: "Spacious", bundle: .module, comment: "Settings: lines far apart.")
    }
  }
}
