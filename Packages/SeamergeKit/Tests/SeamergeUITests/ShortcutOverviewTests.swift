import AppKit
import MergeModel
import Testing

@testable import SeamergeUI

/// Checks what the window Keyboard Shortcuts lists for each kind of window.
@MainActor
@Suite struct ShortcutOverviewTests {
  @Test func mergeListsItsMenusWithGoFirstAndEveryShortcutOfTheMenus() {
    let overview = ShortcutOverview(kind: .merge)
    #expect(overview.groups.map(\.menu) == [.go, .merge, .compare, .edit, .view, .file])
    for group in overview.groups {
      for entry in group.entries {
        let key = entry.command?.keyEquivalent(in: .merge)
        #expect((entry.shortcut != nil) == (key != nil), "\(entry.title)")
      }
    }
    let listed = Set(overview.groups.flatMap(\.entries).compactMap(\.command))
    let withKeys = SessionCommand.allCases.filter {
      $0.keyEquivalent(in: .merge) != nil || !$0.blockModeKeys(in: .merge).isEmpty
    }
    #expect(Set(withKeys).subtracting(listed).isEmpty)
  }

  @Test func commandsOfFindingStandInTheEditGroupWithTheirShortcuts() throws {
    func edit(_ kind: Session.Kind) throws -> [ShortcutOverview.Entry] {
      try #require(ShortcutOverview(kind: kind).groups.first { $0.menu == .edit }).entries
    }
    let comparison = try edit(.diff)
    #expect(comparison.first { $0.command == .find }?.shortcut == "⌘F")
    #expect(comparison.first { $0.command == .findNext }?.shortcut == "⌘G")
    #expect(comparison.first { $0.command == .filterFiles }?.shortcut == "⇧⌘F")
    // Only a merge has a result to replace in, and it has no list of files.
    #expect(!comparison.contains { $0.command == .findAndReplace })
    let merge = try edit(.merge)
    #expect(merge.first { $0.command == .find }?.shortcut == "⌘F")
    #expect(merge.first { $0.command == .findAndReplace }?.shortcut == "⌥⌘F")
    #expect(!merge.contains { $0.command == .filterFiles })
  }

  @Test func shortcutsAreSpelledAsTheMenusShowThem() throws {
    let entries = ShortcutOverview(kind: .merge).groups.flatMap(\.entries)
    let entry = { (command: SessionCommand) in entries.first { $0.command == command } }
    #expect(try #require(entry(.nextChange)).shortcut == "⌥⇧⌘↓")
    #expect(try #require(entry(.nextChange)).singleKeys == "↓")
    #expect(try #require(entry(.useA)).singleKeys == "1 or ←")
    #expect(try #require(entry(.previousPane)).singleKeys == "⇧⇥")
    #expect(try #require(entry(.resetChange)).shortcut == "⌥⌘⌫")
    #expect(try #require(entry(.toggleSourceA)).title == "Toggle A")
    #expect(try #require(entry(.goToLine)).singleKeys == nil)
  }

  @Test func eachEntryIsSpokenAsOneSentence() throws {
    let entries = ShortcutOverview(kind: .merge).groups.flatMap(\.entries)
    let entry = { (command: SessionCommand) in entries.first { $0.command == command } }
    #expect(try #require(entry(.useA)).spokenDescription == "Use A, ⌘1, or 1 or ←")
    #expect(try #require(entry(.goToLine)).spokenDescription == "Go to Line…, ⌘L")
    #expect(try #require(entry(.firstChange)).spokenDescription == "First Change, ↖")
  }

  @Test func mergeListsTheSelectionOfLinesBeforeUseSelectedLinesWithItsKeys() throws {
    let merge = try #require(ShortcutOverview(kind: .merge).groups.first { $0.menu == .merge })
    let use = try #require(merge.entries.firstIndex { $0.command == .useSelectedLines })
    let selection = try #require(use > 0 ? merge.entries[use - 1] : nil)
    #expect(selection.subject == .lineSelection)
    #expect(selection.spokenDescription == "Select Lines of the Change, ⇧↓ or ⇧↑")
    #expect(merge.entries[use].spokenDescription == "Use Selected Lines, ⌘7, or 7")
    let comparison = ShortcutOverview(kind: .diff).groups.flatMap(\.entries)
    #expect(!comparison.contains { $0.subject == .lineSelection })
  }

  @Test func noteOnSingleKeysSpeaksOfTheResultOnlyInAMerge() {
    #expect(ShortcutOverview.singleKeyNote(for: .merge).contains("result"))
    #expect(!ShortcutOverview.singleKeyNote(for: .diff).contains("result"))
  }

  @Test func comparisonLeavesOutConflictsAndDecisionsAndListsTheFiles() {
    let overview = ShortcutOverview(kind: .diff)
    #expect(!overview.groups.map(\.menu).contains(.merge))
    let commands = Set(overview.groups.flatMap(\.entries).compactMap(\.command))
    for command in [
      SessionCommand.nextConflict, .previousConflict, .toggleBase, .toggleResultMaximized,
      .leaveUnresolved,
    ] {
      #expect(!commands.contains(command), "\(command)")
    }
    #expect(commands.isSuperset(of: [.nextFile, .previousFile, .skipRemainingFiles]))
    let nextChange = overview.groups.flatMap(\.entries).first { $0.command == .nextChange }
    #expect(nextChange?.shortcut == "⌥⌘↓")
  }

  @Test func comparisonListsTheCopiesAndTheirKeysAndAMergeDoesNot() {
    let entries = ShortcutOverview(kind: .diff).groups.flatMap(\.entries)
    let entry = { (command: SessionCommand) in entries.first { $0.command == command } }
    #expect(entry(.copyToRight)?.shortcut == "⌥⌘→")
    #expect(entry(.copyToRight)?.singleKeys == "→")
    #expect(entry(.copyToLeft)?.shortcut == "⌥⌘←")
    #expect(entry(.copyToLeft)?.singleKeys == "←")
    #expect(entry(.nextFile)?.shortcut == "⇧⌘]")
    #expect(entry(.previousFile)?.shortcut == "⇧⌘[")
    #expect(entry(.useA) == nil)
    let merge = Set(
      ShortcutOverview(kind: .merge).groups.flatMap(\.entries).compactMap(\.command))
    #expect(merge.isDisjoint(with: [.copyToRight, .copyToLeft]))
  }

  @Test func arrangementsStandInTheViewGroupWithTheirShortcuts() throws {
    func view(_ kind: Session.Kind) -> [ShortcutOverview.Entry] {
      ShortcutOverview(kind: kind).groups.first { $0.menu == .view }?.entries ?? []
    }
    let comparison = view(.diff).filter { $0.command?.lineArrangement != nil }
    #expect(comparison.map(\.title) == ["Aligned Lines", "Connected Sides", "Single Column"])
    #expect(comparison.map(\.shortcut) == ["⌥⌘A", "⌥⇧⌘A", "⌥⌘U"])
    // A merge has no single column.
    let merge = view(.merge).filter { $0.command?.lineArrangement != nil }
    #expect(merge.map(\.title) == ["Aligned Lines", "Connected Sides"])
  }

  @Test func windowStartsWithTheKindOfTheWindowInFrontAndFitsItsContent() throws {
    let controller = ShortcutOverviewWindowController(kind: .diff)
    let window = try #require(controller.window)
    defer { window.close() }
    #expect(window.title == "Keyboard Shortcuts")
    #expect(!window.styleMask.contains(.resizable))
    #expect(window.contentView?.fittingSize.width ?? 0 > 600)
  }
}
