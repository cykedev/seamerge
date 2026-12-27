import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// What VoiceOver hears of the matches of the search: the last of a quick series of changes,
/// once they stay as they are, and nothing once the find bar or the window closes.
///
/// The tests pass the time that the announcer waits themselves; none of them waits for a clock.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SearchAnnouncementTests {
  private static func needleMerge() async throws -> Session {
    try await SampleMerges.merge(
      base: "needle one\nsame\nneedle base\ntail needle\n",
      a: "needle one\nsame\nneedle a\ntail needle\n",
      b: "needle one\nsame\nneedle b\ntail needle\n")
  }

  /// The search reports no matches as it begins; VoiceOver hears only the matches the finder
  /// hands over right after.
  @Test func searchWithMatchesIsHeardAsTheirNumberAlone() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      try driver.type("needle")
      await quietTime.waitForWait { driver.search.matchCount > 0 }
      quietTime.pass()
      await driver.waitForMatches { !driver.announcements.isEmpty }

      let expected = SessionPresentation.matchesAnnouncement(
        matchCount: driver.search.matchCount, paneCount: driver.search.panesWithMatches.count)
      #expect(driver.announcements == [expected])
      #expect(expected != "No matches")
    }
  }

  @Test func searchWithoutMatchesIsHeardOnce() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      try driver.type("haystack")
      await quietTime.waitForWait { true }
      quietTime.pass()
      await driver.waitForMatches { !driver.announcements.isEmpty }

      #expect(driver.announcements == ["No matches"])
      #expect(controller.presentation.searchAnnouncer.waiting == nil)
    }
  }

  /// The finder may take longer than the quiet time to hand over its first match; until then the
  /// search has no matches, which is no result yet.
  @Test func searchStillUnderWayIsNotHeardAsOneWithoutMatches() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      try driver.type("needle")
      await quietTime.waitForWait { driver.search.matchCount == 0 }
      let early = try #require(controller.presentation.searchAnnouncer.waiting)
      quietTime.pass()
      await early.value
      #expect(driver.announcements.isEmpty)

      await quietTime.waitForWait { driver.search.matchCount > 0 }
      quietTime.pass()
      await driver.waitForMatches { !driver.announcements.isEmpty }

      #expect(
        driver.announcements == [
          SessionPresentation.matchesAnnouncement(
            matchCount: driver.search.matchCount, paneCount: driver.search.panesWithMatches.count)
        ])
    }
  }

  @Test func quickTypingIsHeardOnlyAtItsEnd() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      for text in ["h", "ha", "hay", "hays", "haystack"] {
        try driver.type(text)
      }
      await quietTime.waitForWait { true }
      quietTime.pass()
      await driver.waitForMatches { !driver.announcements.isEmpty }

      #expect(driver.announcements == ["No matches"])
    }
  }

  @Test func closingTheFindBarWhileTheAnnouncementWaitsSaysNothing() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      try driver.type("haystack")
      await quietTime.waitForWait { true }
      let waiting = try #require(controller.presentation.searchAnnouncer.waiting)

      driver.perform(.hideFindInterface)
      quietTime.pass()

      #expect(controller.presentation.searchAnnouncer.waiting == nil)
      // Once its task has ended, the announcement has said all it ever will.
      await waiting.value
      #expect(driver.announcements.isEmpty)
    }
  }

  @Test func closingTheWindowWhileTheAnnouncementWaitsSaysNothing() async throws {
    try await withWindow { controller, driver, quietTime in
      #expect(try driver.send(.find))
      try driver.type("haystack")
      await quietTime.waitForWait { true }
      let waiting = try #require(controller.presentation.searchAnnouncer.waiting)

      controller.window?.close()
      quietTime.pass()

      #expect(controller.presentation.searchAnnouncer.waiting == nil)
      // Once its task has ended, the announcement has said all it ever will.
      await waiting.value
      #expect(driver.announcements.isEmpty)
    }
  }

  /// Runs `body` with the window of a merge whose panes hold "needle" here and there, a driver of
  /// its search, and the time its announcer waits, which the test passes.
  private func withWindow(
    _ body: @MainActor (SessionWindowController, SearchDriver, QuietTime) async throws -> Void
  ) async throws {
    try await FindPasteboard.preserving {
      let controller = try Windows.controller(for: try await Self.needleMerge())
      let window = try #require(controller.window)
      defer { window.close() }
      let quietTime = QuietTime()
      try await body(controller, SearchDriver(controller, quietTime: quietTime), quietTime)
    }
  }
}
