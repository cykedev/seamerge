import AppKit
import MergeModel

/// What VoiceOver hears after a command of the View and Compare menus, which changes what the
/// window shows without changing any file: the new state in the words of the menu, and for a
/// comparison made anew how many changes or open conflicts it has.
extension SessionWindowController {
  /// Tells VoiceOver what `command` changed, now that it is carried out.
  func announceOutcome(of command: SessionCommand) {
    guard let outcome = spokenOutcome(of: command) else { return }
    presentation.announce(outcome)
  }

  /// What VoiceOver hears after `command`, or `nil` for a command that says nothing.
  func spokenOutcome(of command: SessionCommand) -> String? {
    let isOn = isSwitchedOn(command)
    switch command {
    case .toggleBase:
      return isOn
        ? String(
          localized: "Base hidden", bundle: .module, comment: "VoiceOver after View > Hide Base.")
        : String(
          localized: "Base shown", bundle: .module, comment: "VoiceOver after View > Show Base.")
    case .toggleResultMaximized:
      return isOn
        ? String(
          localized: "Result maximized", bundle: .module,
          comment: "VoiceOver after View > Maximize Result.")
        : String(
          localized: "Layout restored", bundle: .module,
          comment: "VoiceOver after View > Restore Layout.")
    case .toggleInvisibles:
      return isOn
        ? String(
          localized: "Invisibles shown", bundle: .module,
          comment: "VoiceOver after View > Show Invisibles.")
        : String(
          localized: "Invisibles hidden", bundle: .module,
          comment: "VoiceOver after View > Hide Invisibles.")
    case .toggleIgnoredChanges:
      return isOn
        ? String(
          localized: "Ignored changes shown", bundle: .module,
          comment: "VoiceOver after View > Show Ignored Changes.")
        : String(
          localized: "Ignored changes hidden", bundle: .module,
          comment: "VoiceOver after View > Hide Ignored Changes.")
    case .toggleScrollSynchronization, .toggleLineWrapping, .toggleIdenticalFiles,
      .toggleChangeSpotlight:
      return Self.switchedText(command.title, isOn: isOn)
    case .toggleIgnoreRules:
      return Self.counted(Self.switchedText(command.title, isOn: usesIgnoreRules), count: countText)
    case .showAllLines where phase.hex != nil:
      return String(
        localized: "All bytes shown", bundle: .module,
        comment: "VoiceOver after View > Show All Lines while the window shows bytes.")
    case .collapseUnchangedLines where phase.hex != nil:
      return String(
        localized: "Unchanged bytes collapsed", bundle: .module,
        comment: "VoiceOver after View > Collapse Unchanged Lines while the window shows bytes.")
    case .showAllLines:
      return String(
        localized: "All lines shown", bundle: .module,
        comment: "VoiceOver after View > Show All Lines.")
    case .collapseUnchangedLines:
      return String(
        localized: "Unchanged lines collapsed", bundle: .module,
        comment: "VoiceOver after View > Collapse Unchanged Lines.")
    case .zoomIn, .zoomOut, .actualSize:
      return String(
        localized: "\(command.title), \(Int(fontSize.rounded())) points", bundle: .module,
        comment: "VoiceOver after a command that sizes the text, such as Zoom In, 14 points.")
    case .compareExactly, .ignoreLineEndings, .ignoreWhitespaceChanges, .ignoreAllWhitespace,
      .alignInsertedBytes, .compareByOffset, .showAsText, .showAsHex:
      return Self.counted(command.title, count: countText)
    case .swapSides:
      return String(
        localized: "Sides swapped, \(arrangement.leadingRole.letter) on the left",
        bundle: .module,
        comment: "VoiceOver after Compare > Swap Sides, such as Sides swapped, B on the left.")
    default:
      return nil
    }
  }

  /// The arrangement of the panes now, which says which side stands on the left.
  private var arrangement: PaneArrangement {
    presentation.arrangement
  }

  /// How many changes the comparison has, or how many conflicts of the merge are open, in the
  /// words of the toolbar.
  private var countText: String {
    if let hex = phase.hex {
      return SessionToolbar.countText(currentChange: nil, changeCount: hex.changeCount)
    }
    let changes = presentation.changes
    guard changes.session.kind == .merge else {
      return SessionToolbar.countText(currentChange: nil, changeCount: changes.blocks.count)
    }
    return SessionToolbar.countText(
      openConflictCount: presentation.navigation.openConflictCount,
      hasConflicts: changes.blocks.contains { $0.kind == .conflict })
  }

  /// `title` with whether what it switches is on now, such as “Wrap Lines, on”.
  private static func switchedText(_ title: String, isOn: Bool) -> String {
    isOn
      ? String(
        localized: "\(title), on", bundle: .module,
        comment: "VoiceOver after a command that switches something on, such as Wrap Lines, on.")
      : String(
        localized: "\(title), off", bundle: .module,
        comment: "VoiceOver after a command that switches something off, such as Wrap Lines, off.")
  }

  /// `outcome`, then the count of the changes or open conflicts.
  private static func counted(_ outcome: String, count: String) -> String {
    String(
      localized: "\(outcome). \(count)", bundle: .module,
      comment:
        "VoiceOver after a command that compares anew, such as Ignore Whitespace Changes. 3 Changes."
    )
  }
}
