import Darwin
import Foundation
import GitSupport

extension SeamergeCommand {
  /// Takes the variables of Git out of the environment of the process, and returns the
  /// environment as it was, for the commands of Git that the command itself runs.
  ///
  /// macOS hands the environment of the process on to an app that it starts, and the options of
  /// the launch can add variables but not leave any out. The app outlives the command of Git that
  /// runs the helper, and the variables name the repository of that command alone.
  ///
  /// The process must call this before it starts another thread, which might read the environment
  /// at the same time.
  public static func takeEnvironment() -> [String: String] {
    let environment = ProcessInfo.processInfo.environment
    for name in environment.keys where Git.isVariable(name) {
      unsetenv(name)
    }
    return environment
  }
}
