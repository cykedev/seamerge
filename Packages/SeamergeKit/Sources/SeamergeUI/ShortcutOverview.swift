import AppKit
import MergeModel

/// The keyboard shortcuts of a kind of window, gathered by the menu that holds their commands:
/// what the overview of the shortcuts lists.
struct ShortcutOverview {
  /// A command with its shortcut and the single key that does the same in block mode, or what keys
  /// select, which have no menu item.
  struct Entry: Hashable, Identifiable {
    /// What the entry names.
    enum Subject: Hashable {
      /// A command of a menu.
      case command(SessionCommand)
      /// The selection of lines of the current change with Shift and an arrow key.
      case lineSelection
      /// What the shortcut of Go to Line does beside bytes.
      case goToOffset
      /// The selection of bytes with Shift and an arrow key.
      case byteSelection
      /// The choice between the bytes and their characters with an arrow key, which Copy follows.
      case byteColumn
    }

    /// What the entry names.
    let subject: Subject

    /// The shortcut as the menu shows it, such as “⌥⌘↓”, or `nil` for a command without one.
    let shortcut: String?

    /// The keys that do the same without Command while the result does not take typing, such as
    /// “1 or ←”, or `nil` for a command without any.
    let singleKeys: String?

    var id: Subject { subject }

    /// The command that the entry names, or `nil` for what is none of its own.
    var command: SessionCommand? {
      guard case .command(let command) = subject else { return nil }
      return command
    }

    /// What VoiceOver says for the entry: the title, the shortcut, and the single keys.
    var spokenDescription: String {
      switch (shortcut, singleKeys) {
      case (let shortcut?, let singleKeys?):
        String(
          localized: "\(title), \(shortcut), or \(singleKeys)", bundle: .module,
          comment: "VoiceOver, Keyboard Shortcuts: a command, its shortcut and its single keys.")
      case (let keys?, nil), (nil, let keys?):
        String(
          localized: "\(title), \(keys)", bundle: .module,
          comment: "VoiceOver, Keyboard Shortcuts: a command and its shortcut or single keys.")
      case (nil, nil):
        title
      }
    }

    /// The name of the command: as its menu item shows it while the window starts, and with
    /// the name of its submenu where the item alone would only name a side.
    var title: String {
      switch subject {
      case .command(let command):
        command.submenuTitle == nil ? command.title : command.undoName ?? command.title
      case .lineSelection:
        String(
          localized: "Select Lines of the Change", bundle: .module,
          comment:
            "Keyboard Shortcuts: Shift with an arrow key selects lines for Use Selected Lines.")
      case .goToOffset:
        String(
          localized: "Go to Offset (Hex)", bundle: .module,
          comment: "Keyboard Shortcuts: what the key of Go to Line does while bytes show.")
      case .byteSelection:
        String(
          localized: "Select Bytes (Hex)", bundle: .module,
          comment: "Keyboard Shortcuts: Shift with an arrow key selects bytes.")
      case .byteColumn:
        String(
          localized: "Copy as Bytes or Characters (Hex)", bundle: .module,
          comment:
            "Keyboard Shortcuts: Left and Right Arrow take the selection to the bytes or to their characters."
        )
      }
    }
  }

  /// The commands of one menu that have a shortcut or a single key.
  struct Group: Hashable, Identifiable {
    /// The menu that holds the commands.
    let menu: SessionCommand.Menu

    /// The commands in the order of the menu.
    let entries: [Entry]

    var id: SessionCommand.Menu { menu }
  }

  /// The groups, in the order the overview lists them.
  let groups: [Group]

  /// The shortcuts of a window of `kind`.
  init(kind: Session.Kind) {
    groups = Self.menuOrder.compactMap { menu in
      var entries = SessionCommand.groups(in: menu).joined().compactMap { command in
        Self.entry(for: command, in: kind)
      }
      // The lines are selected before Use Selected Lines takes them.
      if let use = entries.firstIndex(where: { $0.command == .useSelectedLines }) {
        entries.insert(Self.lineSelectionEntry, at: use)
      }
      if kind == .diff {
        entries += Self.entriesOfBytes(in: menu)
      }
      return entries.isEmpty ? nil : Group(menu: menu, entries: entries)
    }
  }

  /// When the single keys work in a window of `kind`: while a pane has the focus, and in a merge
  /// not while one types in the result.
  static func singleKeyNote(for kind: Session.Kind) -> String {
    switch kind {
    case .merge:
      String(
        localized:
          "Single keys work while a pane has the focus, but not while you type in the result.",
        bundle: .module,
        comment: "Keyboard Shortcuts: when the keys without Command work in a merge.")
    case .diff:
      String(
        localized: "Single keys work while a pane has the focus.", bundle: .module,
        comment: "Keyboard Shortcuts: when the keys without Command work in a comparison.")
    }
  }

  /// The menus in the order the overview lists them.
  ///
  /// Go first, since moving through the changes is what one does most, then the decisions. The
  /// Edit menu gives its commands of finding; its standard ones, such as Copy, are no commands
  /// of the session.
  private static let menuOrder: [SessionCommand.Menu] = [
    .go, .merge, .compare, .edit, .view, .file,
  ]

  /// The commands that only a merge has: a comparison has neither conflicts nor a result.
  private static let mergeCommands: Set<SessionCommand> = Set(
    SessionCommand.groups(in: .merge).joined()
  ).union([.nextConflict, .previousConflict, .toggleBase, .toggleResultMaximized, .findAndReplace])

  /// The commands that only a comparison has: a merge takes the text of a side with Use A and
  /// Use B.
  private static let comparisonCommands: Set<SessionCommand> = [
    .copyToRight, .copyToLeft, .copyAllChangesToRight, .copyAllChangesToLeft,
  ]

  private static func entry(for command: SessionCommand, in kind: Session.Kind) -> Entry? {
    if kind == .diff && mergeCommands.contains(command) { return nil }
    if kind == .merge && comparisonCommands.contains(command) { return nil }
    let shortcut = command.keyEquivalent(in: kind).map { symbols(for: $0.key, $0.modifiers) }
    let singleKeys = singleKeys(of: command, in: kind)
    guard shortcut != nil || singleKeys != nil else { return nil }
    return Entry(subject: .command(command), shortcut: shortcut, singleKeys: singleKeys)
  }

  /// Shift-Down Arrow and Shift-Up Arrow, which select lines of the current change in the pane
  /// of an input.
  private static let lineSelectionEntry = Entry(
    subject: .lineSelection, shortcut: nil,
    singleKeys: either(
      symbols(for: SessionCommand.downArrow, .shift),
      or: symbols(for: SessionCommand.upArrow, .shift)))

  /// The keys that act on bytes alone and go with the commands of `menu`.
  private static func entriesOfBytes(in menu: SessionCommand.Menu) -> [Entry] {
    switch menu {
    case .go:
      [
        Entry(
          subject: .goToOffset,
          shortcut: SessionCommand.goToLine.keyEquivalent(in: .diff).map {
            symbols(for: $0.key, $0.modifiers)
          }, singleKeys: nil)
      ]
    case .edit:
      [
        Entry(
          subject: .byteSelection, shortcut: nil,
          singleKeys: either(
            symbols(for: SessionCommand.rightArrow, .shift),
            or: symbols(for: SessionCommand.downArrow, .shift))),
        Entry(
          subject: .byteColumn, shortcut: nil,
          singleKeys: either(
            symbols(for: SessionCommand.leftArrow, []),
            or: symbols(for: SessionCommand.rightArrow, []))),
      ]
    case .file, .view, .compare, .merge: []
    }
  }

  /// The keys of block mode, each told only once: Shift-Tab arrives as two characters.
  private static func singleKeys(of command: SessionCommand, in kind: Session.Kind) -> String? {
    var spelled: [String] = []
    for keystroke in command.blockModeKeys(in: kind) {
      let symbol = symbols(for: keystroke.key, keystroke.modifiers)
      if !spelled.contains(symbol) {
        spelled.append(symbol)
      }
    }
    switch spelled.count {
    case 0: return nil
    case 1: return spelled[0]
    default:
      precondition(spelled.count == 2, "A command has at most two single keys")
      return either(spelled[0], or: spelled[1])
    }
  }

  /// Two single keys that do the same, such as “1 or ←”.
  private static func either(_ key: String, or otherKey: String) -> String {
    String(
      localized: "\(key) or \(otherKey)", bundle: .module,
      comment: "Keyboard Shortcuts: two single keys that do the same, such as “1 or ←”.")
  }

  /// A key with its modifiers in the symbols and order of the menus: ⌃⌥⇧⌘, then the key.
  ///
  /// A brace is the bracket key with Shift, as the keyboard has it.
  static func symbols(for key: String, _ modifiers: NSEvent.ModifierFlags) -> String {
    var modifiers = modifiers
    var key = key
    if let bracket = shiftedKeys[key] {
      modifiers.insert(.shift)
      key = bracket
    }
    let flags: [(NSEvent.ModifierFlags, String)] = [
      (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    let prefix = flags.filter { modifiers.contains($0.0) }.map(\.1).joined()
    return prefix + (keySymbols[key] ?? key.uppercased())
  }

  /// The keys that are another key with Shift, by the key without it.
  private static let shiftedKeys = ["{": "[", "}": "]"]

  private static let keySymbols: [String: String] = [
    SessionCommand.upArrow: "↑", SessionCommand.downArrow: "↓",
    SessionCommand.leftArrow: "←", SessionCommand.rightArrow: "→",
    SessionCommand.backspace: "⌫", SessionCommand.home: "↖", SessionCommand.end: "↘",
    SessionCommand.tab: "⇥", SessionCommand.backTab: "⇥", "\r": "↩", "\u{3}": "⌤",
    SessionCommand.space: String(
      localized: "Space", bundle: .module,
      comment: "Keyboard Shortcuts: the space bar, a single key of a command."),
  ]
}

extension SessionCommand.Menu {
  /// The title of the menu in the menu bar.
  var title: String {
    switch self {
    case .file: String(localized: "File", bundle: .module, comment: "Menu bar.")
    case .edit: String(localized: "Edit", bundle: .module, comment: "Menu bar.")
    case .view: String(localized: "View", bundle: .module, comment: "Menu bar.")
    case .go: String(localized: "Go", bundle: .module, comment: "Menu bar.")
    case .compare:
      String(localized: "Compare", bundle: .module, comment: "Menu bar: the comparison modes.")
    case .merge:
      String(localized: "Merge", bundle: .module, comment: "Menu bar: the decisions of a merge.")
    }
  }
}
