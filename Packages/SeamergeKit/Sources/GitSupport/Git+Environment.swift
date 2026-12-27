import Foundation

extension Git {
  /// The environment in which the app asks Git: that of the process, without any variable of
  /// Git.
  ///
  /// The app inherits the environment of whatever starts it. If `git difftool` does, through the
  /// helper, that environment names the repository and the configuration of this one run, while
  /// the app goes on to open files of any repository. The helper itself works for the command of
  /// Git that runs it, so it passes the whole environment instead.
  public static var appEnvironment: [String: String] {
    ProcessInfo.processInfo.environment.filter { name, _ in !isVariable(name) }
  }

  /// Whether the environment variable `name` is one of Git, such as `GIT_DIR`.
  package static func isVariable(_ name: String) -> Bool {
    name.hasPrefix("GIT_")
  }
}
