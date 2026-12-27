import Foundation
import Testing

/// That the sandbox every test of the coordinator starts with turns off the animations of
/// windows, so that a test that shows a window while the display is off holds no thread.
@MainActor
@Suite(.serialized) struct WindowAnimationsTests {
  @Test func sandboxTurnsThemOff() throws {
    let defaults = UserDefaults.standard
    var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    arguments[WindowAnimations.settingKey] = nil
    defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

    _ = try ServiceSandbox()

    #expect(defaults.object(forKey: WindowAnimations.settingKey) as? Bool == false)
  }
}
