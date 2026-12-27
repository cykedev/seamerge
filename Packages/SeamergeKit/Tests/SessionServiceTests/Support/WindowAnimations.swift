import Foundation

/// The animations of windows in the test process.
///
/// While the display is off, the animation that shows a window never ends and holds a dispatch
/// thread until the process exits. Past 64 such threads, the connections of the helper get none,
/// and the test that waits for one hangs.
@MainActor
enum WindowAnimations {
  /// The setting of AppKit that turns the animations of windows on or off.
  static let settingKey = "NSAutomaticWindowAnimationsEnabled"

  /// Turns the animations of windows off for the rest of the process.
  ///
  /// The setting goes into the argument domain, as if the process had been launched with it, so
  /// it ends with the process and never reaches the settings of the user.
  static func turnOff() {
    var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    arguments[settingKey] = false
    UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
  }
}
