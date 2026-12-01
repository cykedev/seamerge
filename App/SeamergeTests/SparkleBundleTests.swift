import AppKit
import Testing

/// How the built app carries Sparkle and what every installed copy relies on: the identifier of
/// the bundle, the feed and key of its updates, the place of its helper, and the texts of Sparkle
/// in English only.
@MainActor
struct SparkleBundleTests {
  /// An installed copy finds its updates only at this address and with this key, and keeps its
  /// settings only under this identifier.
  @Test func infoOfTheAppKeepsItsIdentifierAndTheFeedAndKeyOfItsUpdates() throws {
    let info = try #require(
      NSDictionary(contentsOf: try builtApp().appending(path: "Contents/Info.plist")))

    #expect(info["CFBundleIdentifier"] as? String == "app.eiden.seamerge")
    #expect(info["SUFeedURL"] as? String == "https://www.seamerge.app/appcast.xml")
    #expect(info["SUPublicEDKey"] as? String == "CzC9DFRSgidOhefEywKZlD9m8JMU5OrAqVpoVCGCNdQ=")
  }

  @Test func infoOfTheAppTurnsOffProfileAndInstallsWithoutAClick() throws {
    let info = try #require(
      NSDictionary(contentsOf: try builtApp().appending(path: "Contents/Info.plist")))

    #expect(info["SUEnableSystemProfiling"] as? Bool == false)
    #expect(info["SUAllowsAutomaticUpdates"] as? Bool == false)
    #expect(info["SUScheduledCheckInterval"] as? Int == 86_400)
  }

  /// Git, Tower, the link in `/usr/local/bin` and the guide run the helper at this place, and
  /// scripts read its version from one line.
  @Test func helperLiesInTheBundleAndPrintsItsVersionOnOneLine() throws {
    let app = try builtApp()
    let helper = app.appending(path: "Contents/Helpers/seamerge")
    let version = try #require(
      Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String)
    #expect(FileManager.default.isExecutableFile(atPath: helper.path))
    let process = Process()
    process.executableURL = helper
    process.arguments = ["--version"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice

    try process.run()
    let printed = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    #expect(process.terminationStatus == 0)
    #expect(String(decoding: printed, as: UTF8.self) == "seamerge \(version)\n")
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
