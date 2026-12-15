import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// What VoiceOver hears where a jump that the user asked for lands: the block in the words of
/// the rotors and its line, or that no block lies in the direction; nothing while the window
/// loads.
@MainActor
@Suite struct JumpAnnouncementTests {
  @Test func jumpToTheNextConflictSaysWhichConflictAndItsLine() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    try press("n", in: controller)

    #expect(announcements == ["Conflict 2 of 30, open, Line 18"])
  }

  @Test func jumpInAComparisonSaysWhichChange() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    try press(SessionCommand.downArrow, modifiers: [.function, .numericPad], in: controller)

    #expect(announcements.count == 1)
    #expect(announcements.first?.hasPrefix("Change 2 of 3, Line ") == true)
  }

  @Test func keyThatJumpsNowhereSaysSo() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    let presentation = controller.presentation
    let isOpen = presentation.navigation.isOpenConflict
    let lastConflict = try #require(presentation.changes.blocks.indices.last(where: { isOpen[$0] }))
    presentation.setCurrentBlock(lastConflict)
    var announcements: [String] = []
    presentation.announce = { announcements.append($0) }

    try press("n", in: controller)

    #expect(announcements == ["No next conflict"])
  }

  @Test func markOfTheOverviewBarSaysWhereItLeads() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.presentation.overviewBar(
      controller.presentation.sourcesOverviewBar, didSelectBlock: 2)

    #expect(announcements == ["Change 3 of 60, Line 13"])
  }

  @Test func blockThatNoRotorHoldsHasNoSpokenPlace() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    let presentation = controller.presentation
    var announcements: [String] = []
    presentation.announce = { announcements.append($0) }

    let outside = presentation.changes.blocks.count
    #expect(presentation.spokenPlace(ofBlock: outside) == nil)
    presentation.announcePlace(ofBlock: outside)

    #expect(announcements.isEmpty)
  }

  @Test func blockMadeCurrentByTheWindowItselfIsNotAnnounced() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.presentation.setCurrentBlock(5)

    #expect(announcements.isEmpty)
  }

  @Test func decisionColumnTellsTheCurrentBlockAsItsValue() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    defer { controller.window?.close() }
    let column = try controller.presentation.mergeDecisionColumn

    #expect(column.accessibilityValue() as? String == "Conflict 1 of 30, open, Line 8")
    controller.perform(.useB)
    controller.presentation.setCurrentBlock(1)
    #expect(column.accessibilityValue() as? String == "Conflict 1 of 30, resolved, Line 8")
  }
}
