import AppKit
import os

/// The user guide of the app, online beside its code, which Help > Seamerge Help opens in the
/// browser.
@MainActor
final class UserGuide: NSObject {
  /// The address of the guide.
  let url: URL

  private let open: (URL) -> Bool

  /// Opens the guide at `url` with `open`, which tells whether it could.
  init(url: URL = UserGuide.url(of: .main), open: @escaping (URL) -> Bool) {
    self.url = url
    self.open = open
  }

  /// Opens the guide, the action of Help > Seamerge Help.
  @objc func showUserGuide(_ sender: Any?) {
    if !open(url) {
      Self.logger.error("The user guide did not open at \(self.url.absoluteString)")
    }
  }

  /// The guide of the app in `bundle` as it stands at the tag of its version, so that it
  /// describes the version that runs, or on the main branch for a build of the development,
  /// whose version no tag names.
  static func url(of bundle: Bundle) -> URL {
    #if DEBUG
      let isDevelopmentBuild = true
    #else
      let isDevelopmentBuild = false
    #endif
    return url(
      version: bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
      isDevelopmentBuild: isDevelopmentBuild)
  }

  /// The guide at the tag of `version`, or on the main branch for a build of the development or
  /// without a version.
  static func url(version: String?, isDevelopmentBuild: Bool) -> URL {
    let reference = isDevelopmentBuild ? nil : version.map { "v\($0)" }
    let address =
      "https://github.com/cykedev/seamerge/blob/\(reference ?? "main")/Documentation/UserGuide.md"
    guard let url = URL(string: address) else {
      preconditionFailure("The address of the user guide is no URL: \(address)")
    }
    return url
  }

  private static let logger = Logger(category: "App")
}
