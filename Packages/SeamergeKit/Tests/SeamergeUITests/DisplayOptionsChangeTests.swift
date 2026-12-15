import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Windows that follow the accessibility settings of the system as they change while they are
/// open: Settings and the sheet of Change Files.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct DisplayOptionsChangeTests {
  @Test func settingsTurnTheirPagesAndMarkTheTrialAsTheSettingsSayNow() throws {
    let controller = SettingsWindowController(
      settings: .private(), updates: nil, displayOptions: DisplayOptions())
    defer { controller.window?.close() }
    #expect(!controller.tabs.transitionOptions.isEmpty)
    let options = DisplayOptions(increasesContrast: true, reducesMotion: true)

    controller.displayOptions = options

    #expect(controller.tabs.transitionOptions.isEmpty)
    let appearance = try #require(NSAppearance(named: .aqua))
    let mark = Contrast.resolve(controller.ignoredText.trialField.markColor, in: appearance)
    let expected = Contrast.resolve(options.theme.ignoredDifferenceFill, in: appearance)
    #expect(mark == expected)
  }

  @Test func openSheetOfChangeFilesTakesTheNewSettings() async throws {
    let controller = try Windows.controller(for: try await WritableComparisons.greeting())
    let window = try #require(controller.window)
    defer { window.close() }
    controller.changeFiles(nil)
    let sheet = try #require(controller.changeFilesSheet)
    let options = DisplayOptions(increasesContrast: true, differentiatesWithoutColor: true)

    controller.displayOptions = options

    #expect(sheet.displayOptions == options)
    window.attachedSheet.map(window.endSheet)
  }
}
