import AppKit
import Testing

/// How the built app carries Sparkle: its settings in the information of the app and its texts in
/// English only.
@MainActor
struct SparkleBundleTests {
  @Test func infoOfTheAppNamesASecureFeedAndTurnsOffProfileAndInstallsWithoutAClick() throws {
    let info = try #require(
      NSDictionary(contentsOf: try builtApp().appending(path: "Contents/Info.plist")))

    let feed = try #require((info["SUFeedURL"] as? String).flatMap(URL.init(string:)))
    #expect(feed.scheme == "https")
    #expect(feed.host() == "www.seamerge.app")
    #expect(info["SUEnableSystemProfiling"] as? Bool == false)
    #expect(info["SUAllowsAutomaticUpdates"] as? Bool == false)
    #expect(info["SUScheduledCheckInterval"] as? Int == 86_400)
    let key = try #require((info["SUPublicEDKey"] as? String).flatMap { Data(base64Encoded: $0) })
    #expect(key.count == 32)
  }

  @Test func builtAppKeepsNoTranslationOfSparkleButItsEnglish() throws {
    let resources = try builtApp().appending(
      path: "Contents/Frameworks/Sparkle.framework/Versions/B/Resources")

    let folders = try FileManager.default.contentsOfDirectory(atPath: resources.path)
      .filter { $0.hasSuffix(".lproj") }

    #expect(folders == ["Base.lproj"])
  }

  /// The app that the scheme builds next to the tests.
  private func builtApp() throws -> URL {
    let app = Bundle(for: AppDelegate.self).bundleURL.deletingLastPathComponent()
      .appending(path: "Seamerge.app")
    try #require(FileManager.default.fileExists(atPath: app.path), "No app at \(app.path)")
    return app
  }
}
