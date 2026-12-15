import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// What VoiceOver hears after the commands of the View and Compare menus: the new state in the
/// words of the menu, and the count where the comparison changes.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ViewAnnouncementTests {
  @Test func commandsOfTheViewMenuSayWhatTheyChanged() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.manyBlocks(lineCount: 600, spacing: 30))
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let commands: [SessionCommand] = [
      .toggleBase, .toggleBase, .toggleResultMaximized, .toggleResultMaximized,
      .toggleScrollSynchronization, .toggleInvisibles, .toggleInvisibles, .toggleLineWrapping,
      .showAllLines, .collapseUnchangedLines,
    ]
    for command in commands {
      #expect(controller.canPerform(command), "\(command)")
      controller.perform(command)
    }
    controller.perform(.zoomIn)
    let zoomedSize = Int(controller.fontSize)
    controller.perform(.actualSize)

    #expect(
      announcements == [
        "Base hidden", "Base shown", "Result maximized", "Layout restored",
        "Synchronize Scrolling, off", "Invisibles shown", "Invisibles hidden", "Wrap Lines, on",
        "All lines shown", "Unchanged lines collapsed", "Zoom In, \(zoomedSize) points",
        "Actual Size, \(Int(controller.fontSize)) points",
      ])
  }

  @Test func zoomAtTheEndOfTheStepsSaysNothing() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let largest = try #require(SessionWindowController.fontSizes.last)
    controller.fontSize = largest

    controller.zoomIn(nil)
    controller.fontSize = controller.settings.fontSize
    controller.actualSize(nil)

    #expect(controller.fontSize == controller.settings.fontSize)
    #expect(announcements.isEmpty)
  }

  @Test func newComparisonModeSaysItsNameAndTheCount() async throws {
    let controller = try Windows.controller(
      for: try await SampleDiffs.diff(
        old: "a\nb  c\nd\n", new: "a\nb c\nd\ne\n", mode: .exact))
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    await controller.switchComparison(to: ComparisonOptions(mode: .ignoreWhitespaceAmount))

    #expect(announcements == ["Ignore Whitespace Changes. 1 Change"])
  }

  @Test func swappingTheSidesSaysWhichSideIsOnTheLeft() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.perform(.swapSides)
    controller.perform(.swapSides)

    #expect(announcements == ["Sides swapped, B on the left", "Sides swapped, A on the left"])
  }

  @Test func expandingARunSaysHowManyLinesItShows() async throws {
    let controller = try Windows.controller(
      for: try await SampleMerges.manyBlocks(lineCount: 600, spacing: 30))
    defer { controller.window?.close() }
    let pane = controller.layout.sourcePanes[0].pane
    let run = try #require(pane.collapsedRuns.first)
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.presentation.pane(pane, didAskToExpand: run)

    #expect(announcements == ["Expanded \(run.rows.count) unchanged lines"])
  }
}
