import AppKit
import Testing

@testable import SeamergeUI

/// A file with conflict markers among the recent comparisons: its line, and what opening it from
/// the list does once its conflicts are gone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct RecentConflictFileTests {
  @Test func lineNamesTheFileAndItsKindWithTheSymbolOfAMerge() throws {
    let files = try SampleFiles()
    let fixture = try WelcomeFixture()
    let resolved = FileComparison(resolvingConflictsIn: try files.file("Login.swift"))
    fixture.recentComparisons.add(resolved)
    let table = fixture.controller.recentList.tableView

    let cell = try #require(
      table.view(atColumn: 0, row: 1, makeIfNecessary: true) as? RecentComparisonCell)

    #expect(cell.namesLabel.stringValue == "Login.swift")
    #expect(cell.kindLabel.stringValue == "Conflicts in File ·")
    #expect(cell.folderLabel.stringValue == resolved.folder)
    #expect(resolved.symbolName == WelcomeSidebar.mergeSymbol)
    #expect(cell.symbolView.image != nil)
    #expect(cell.accessibilityLabel() == "Resolve the conflicts in Login.swift")
  }

  /// Opened again from the list once its conflicts were resolved elsewhere, the file says so in
  /// a sheet on the window, which has no sheet of files for it.
  @Test func fileWithoutConflictsAnyMoreSaysSoOnTheWindow() async throws {
    let files = try SampleFiles()
    let fixture = try WelcomeFixture()
    let file = try files.file("Login.swift")
    let resolved = FileComparison(resolvingConflictsIn: file)
    fixture.recentComparisons.add(resolved)
    fixture.opener.failure = SessionLoadingError.noConflictMarkers(file)

    fixture.controller.open(resolved)
    await fixture.panels.nextFailure()

    #expect(fixture.panels.failures == ["“Login.swift” has no conflict markers."])
    #expect(fixture.controller.filesSheet == nil)
    #expect(fixture.recentComparisons.comparisons == [resolved])
  }
}
