import AppKit
import Testing

@testable import SeamergeUI

/// Draws the window Settings for the visual review, in every look.
@MainActor
@Suite(.serialized) struct SettingsPicturesTests {
  @Test(arguments: Look.all)
  func settingsArePictured(look: Look) throws {
    let controller = SettingsWindowController(
      settings: .private(), updates: UpdateSettingDouble(checksAutomatically: true))
    let window = try #require(controller.window)
    defer { window.close() }
    window.colorSpace = .sRGB
    window.appearance = look.appearance
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: "settings-\(look.name)")
  }

  @Test(arguments: Look.all)
  func imageSettingsArePictured(look: Look) throws {
    let controller = SettingsWindowController(
      settings: .private(), updates: nil,
      displayOptions: DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
    )
    let window = try #require(controller.window)
    defer { window.close() }
    window.colorSpace = .sRGB
    window.appearance = look.appearance
    controller.tabs.selectedTabViewItemIndex = 2
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: "settings-images-\(look.name)")
  }
}
