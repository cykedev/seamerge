import AppKit
import Testing

@testable import SeamergeUI

extension SessionWindowController {
  /// Chooses `view` as its item of View > Show As does, and waits until the files show so.
  func choose(_ view: FileView) async throws {
    #expect(canPerform(view.command), "\(view) is offered")
    perform(view.command)
    try await untilShown(as: view)
  }

  /// Waits until the files show as `view` and nothing else is about to show.
  func untilShown(as view: FileView) async throws {
    try await Polling.until(
      { shownView == view && readingAnew == nil && !comparisonSwitcher.isComparing },
      remaining: "the files as \(view)")
    window?.contentView?.layoutSubtreeIfNeeded()
  }

  /// What the items of View > Show As show now: whether each can be chosen, and which is checked.
  var showAsItems: [String] {
    SessionCommand.fileViews.map { command in
      let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
      let isValid = validateUserInterfaceItem(item)
      return (item.state == .on ? "✓" : "") + (isValid ? item.title : "(\(item.title))")
    }
  }
}
