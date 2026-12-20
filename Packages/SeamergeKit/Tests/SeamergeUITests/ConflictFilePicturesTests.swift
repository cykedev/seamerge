import AppKit
import FolderCompare
import Testing
import TextBasics

@testable import SeamergeUI

/// Draws the pictures of the ways a file with conflict markers comes into the welcome window
/// for the visual review: its line among the recent comparisons in every look, and the sheets
/// on the window when the file gives no sides.
@MainActor
@Suite(.serialized) struct ConflictFilePicturesTests {
  @Test(arguments: Look.all)
  func recentFileWithConflictMarkersIsPictured(look: Look) async throws {
    let files = try SampleFiles()
    let fixture = try await fixture(look: look, options: DisplayOptions())
    try addRecentComparisons(to: fixture, in: files)
    try picture(fixture, look: look, named: "welcome-recent-conflict-file-\(look.name)")
  }

  @Test(arguments: [
    ("without-color", DisplayOptions(differentiatesWithoutColor: true)),
    ("reduced-transparency", DisplayOptions(reducesTransparency: true)),
  ])
  func recentFileWithConflictMarkersIsPicturedWithTheOtherSettings(
    setting: (name: String, options: DisplayOptions)
  ) async throws {
    let files = try SampleFiles()
    for look in [Look.light, .dark] {
      let fixture = try await fixture(look: look, options: setting.options)
      try addRecentComparisons(to: fixture, in: files)
      try picture(
        fixture, look: look, named: "welcome-recent-conflict-file-\(setting.name)-\(look.name)")
    }
  }

  /// The sheets on the welcome window for a file from File > Resolve Conflicts in File… or from
  /// the recent comparisons that gives no sides; none names Git.
  @Test(arguments: [Look.light, .dark])
  func sheetsOfAFileThatGivesNoSidesArePictured(look: Look) throws {
    let file = URL(filePath: "/r/Login.swift")
    let errors: [(String, SessionLoadingError)] = [
      ("without-markers", .noConflictMarkers(file)),
      (
        "broken-markers",
        .malformedConflictMarkers(file, ConflictMarkupError(line: 12, problem: .unclosedConflict))
      ),
    ]
    for (name, error) in errors {
      let alert = NSAlert(error: error)
      try Rendering.write(
        try Rendering.bitmap(of: alert, in: look), named: "resolve-\(name)-\(look.name)")
      let texts = [alert.messageText, alert.informativeText] + alert.buttons.map(\.title)
      #expect(!texts.joined().contains("Git"), "\(name)")
    }
  }

  private func fixture(look: Look, options: DisplayOptions) async throws -> WelcomeFixture {
    var options = options
    options.increasesContrast = options.increasesContrast || look.increasesContrast
    let (fixture, _) = try integrationFixture(.setUp, displayOptions: options)
    await fixture.controller.readIntegrationStatus()
    return fixture
  }

  private func addRecentComparisons(to fixture: WelcomeFixture, in files: borrowing SampleFiles)
    throws
  {
    fixture.recentComparisons.add(
      FileComparison(left: try files.file("Theme.json"), right: try files.file("Theme old.json")))
    fixture.recentComparisons.add(
      FileComparison(
        left: try files.file("Package.swift"), base: try files.file("Package base.swift"),
        right: try files.file("Package mine.swift")))
    fixture.recentComparisons.add(
      FileComparison(
        folders: FolderPair(
          left: try files.subfolder("Orders 1.0"), right: try files.subfolder("Orders 1.1"))))
    fixture.recentComparisons.add(
      FileComparison(resolvingConflictsIn: try files.file("LoginView.swift")))
  }

  private func picture(_ fixture: WelcomeFixture, look: Look, named name: String) throws {
    let window = fixture.window
    window.colorSpace = .sRGB
    window.appearance = look.appearance
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(try Rendering.bitmap(of: window), named: name)
  }
}
