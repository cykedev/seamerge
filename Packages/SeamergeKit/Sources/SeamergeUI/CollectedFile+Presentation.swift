import AppKit
import FolderCompare
import PaneKit

extension CollectedFile.Change {
  /// How the list shows what happened to a file: a letter as in Git on a field in the color of
  /// the change, and a word for VoiceOver and the help tag.
  struct Presentation {
    /// The letter on the field, as Git writes it; an equals sign for a file whose sides are the
    /// same, a question mark for one that cannot be read.
    let letter: String

    /// The word for what happened.
    let word: String

    /// The side whose color the field takes: that of the side that has the file alone, the
    /// earlier side for a deleted file and the later side for an added one, as in the panes;
    /// `nil` for a gray field.
    let colorRole: ColorRole?

    /// Why a side cannot be read, for a file whose sides cannot be compared.
    let reason: String?

    /// The help tag of a row: the whole path and what happened, and why where a side cannot be
    /// read.
    func toolTip(for path: String) -> String {
      guard let reason else {
        return String(
          localized: "\(path) (\(word))", bundle: .module,
          comment:
            "Help tag of a file in the sidebar: its path and what happened, such as Sources/App.swift (Modified)."
        )
      }
      return String(
        localized: "\(path) (\(word): \(reason))", bundle: .module,
        comment:
          "Help tag of a file in the sidebar that cannot be read: its path, the state and the reason, such as Logs (Can’t Read: You don’t have permission.)."
      )
    }

    fileprivate init(letter: String, word: String, colorRole: ColorRole?, reason: String? = nil) {
      self.letter = letter
      self.word = word
      self.colorRole = colorRole
      self.reason = reason
    }
  }

  /// How the list shows the change.
  var presentation: Presentation {
    switch self {
    case .modified:
      Presentation(
        letter: String(
          localized: "file-status.modified", defaultValue: "M", bundle: .module,
          comment: "Sidebar: the letter of a modified file, as Git writes it."),
        word: String(
          localized: "Modified", bundle: .module,
          comment: "A file in the sidebar whose two sides differ."),
        colorRole: nil)
    case .added:
      Presentation(
        letter: String(
          localized: "file-status.added", defaultValue: "A", bundle: .module,
          comment: "Sidebar: the letter of an added file, as Git writes it."),
        word: String(
          localized: "Added", bundle: .module,
          comment: "A file in the sidebar that has no earlier side."),
        colorRole: .b)
    case .deleted:
      Presentation(
        letter: String(
          localized: "file-status.deleted", defaultValue: "D", bundle: .module,
          comment: "Sidebar: the letter of a deleted file, as Git writes it."),
        word: String(
          localized: "Deleted", bundle: .module,
          comment: "A file in the sidebar that has no later side."),
        colorRole: .a)
    case .identical:
      Presentation(
        letter: String(
          localized: "file-status.identical", defaultValue: "=", bundle: .module,
          comment: "Sidebar: the sign of a file whose two sides hold the same bytes."),
        word: String(
          localized: "Identical", bundle: .module,
          comment: "A file in the sidebar whose two sides hold the same bytes."),
        colorRole: nil)
    case .unreadable(let reason):
      Presentation(
        letter: String(
          localized: "file-status.unreadable", defaultValue: "?", bundle: .module,
          comment: "Sidebar: the sign of a file or folder of which a side cannot be read."),
        word: String(
          localized: "Can’t Read", bundle: .module,
          comment: "A file or folder in the sidebar of which a side cannot be read."),
        colorRole: nil, reason: reason)
    }
  }
}
