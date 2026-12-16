import Foundation

/// The version of the app, as About Seamerge, the welcome window and `seamerge --version` show
/// it.
///
/// Only a release carries the bare version of `App/Config/Version.xcconfig`. Every other build,
/// from Xcode or from `Scripts/check.sh`, marks it as a development build with
/// ``developmentMark``, such as 1.0.0+dev, since no tag and no release names what it holds.
struct AppVersion: Equatable {
  /// The build metadata that marks the version of a development build.
  static let developmentMark = "+dev"

  /// The version as the bundle states it, such as 1.0.0 or 1.0.0+dev.
  let text: String

  /// The version `text`.
  init(_ text: String) {
    self.text = text
  }

  /// The version of the app in `bundle`, or none if the bundle states none.
  init?(of bundle: Bundle) {
    guard let text = bundle.infoDictionary?["CFBundleShortVersionString"] as? String else {
      return nil
    }
    self.init(text)
  }

  /// Whether the version is that of a development build rather than of a release.
  var isDevelopmentBuild: Bool {
    text.hasSuffix(Self.developmentMark)
  }
}
